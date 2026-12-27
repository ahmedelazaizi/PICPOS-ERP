// The quick sale and the A4 invoice, with the baskets the tables are held to
// (`table_tax_screens_test.dart`): what the cashier is shown = what is
// collected = the invoice = the ledger.
//
// The real path: CartController -> CheckoutController -> the sale writer.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/domain/usecases/sales/cart_settlement_plan.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/checkout_controller.dart';

import '../pg_e2e/pg_world.dart' show freshPg;
import '../support/fleet_harness.dart' show FleetEngine, pgFleetSkip;
import '../support/tax_baskets.dart';

String _money(Money m) => '${fils(m.total)} (tax ${fils(m.tax)})';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final engine in FleetEngine.values) {
    group('on ${engine.name}', () {
      late AppDatabase db;
      late ProviderContainer container;
      late Map<String, int> ids;

      CartController cart() => container.read(cartControllerProvider.notifier);
      CartState shown() => container.read(cartControllerProvider);
      CheckoutController checkout() =>
          container.read(checkoutControllerProvider.notifier);
      String? refusal() => container.read(checkoutControllerProvider).error;

      setUp(() async {
        SyncInterceptor.instance = null;
        db = engine == FleetEngine.postgres
            ? await freshPg()
            : AppDatabase.forTesting();
        await db.syncDefaultAccounts();
        ids = await insertTaxDishes(db);
        await db.setSetting('pos_default_tax_rate', '0.16');
        await db.setSetting('tax_enabled', 'true');
        await db.openShift(1, 0);
        container = ProviderContainer(overrides: [
          databaseProvider.overrideWith((ref) => db),
          branchScopeProvider
              .overrideWith((ref) async => const BranchScope.fullAccess()),
        ]);
      });
      tearDown(() async {
        SyncInterceptor.instance = null;
        container.dispose();
        if (engine == FleetEngine.sqlite) await db.close();
      });

      /// Opens the till: the cart reads the shop's settings.
      Future<void> openTill({required bool inclusive}) async {
        await db.setSetting('prices_include_tax', '$inclusive');
        container.listen(cartControllerProvider, (_, _) {});
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }

      Future<void> ring(TaxBasket basket) async {
        for (final e in basket.lines.entries) {
          final dish = await container
              .read(productRepositoryProvider)
              .getProductById(ids[e.key.code]!);
          cart().addItem(dish!, quantity: e.value);
        }
        if (basket.discountType == 'percent') cart().setDiscount(basket.discount);
        if (basket.discountType == 'amount') {
          cart().setInvoiceDiscountAmount(basket.discount);
        }
      }

      Future<SalesInvoiceData> invoiceOf(int id) => (db.select(db.salesInvoices)
            ..where((i) => i.id.equals(id)))
          .getSingle();

      for (final inclusive in [true, false]) {
        test(
            'quick sale, prices ${inclusive ? 'with' : 'without'} tax: '
            'shown = collected = invoice = ledger', () async {
          await openTill(inclusive: inclusive);
          final got = <String, String>{};
          final want = <String, String>{};
          for (final basket in taxBaskets) {
            await ring(basket);
            cart().toggleTax(true);
            final asked = (
              total: shown().total,
              tax: shown().totals.taxAmount,
            );
            final ok =
                await checkout().processPayment(method: 'cash', total: asked.total);
            final invoice = ok
                ? await invoiceOf(
                    container.read(checkoutControllerProvider).lastInvoiceId!)
                : null;
            got[basket.name] = 'shown ${_money(asked)}, '
                '${invoice == null ? 'refused: ${refusal()}' : 'invoice '
                    '${_money((total: invoice.total, tax: invoice.tax))}, '
                    'paid ${fils(invoice.paid)}, '
                    'ledger ${_money(await ledgerOf(db, invoice.id))}'}';
            final due = _money(basket.due(inclusive: inclusive));
            want[basket.name] = 'shown $due, invoice $due, '
                'paid ${basket.due(inclusive: inclusive).total}, ledger $due';
            cart().clearCart();
          }
          expect(got, want);
        });

        test(
            'quick sale with the tax off, prices ${inclusive ? 'with' : 'without'} '
            'tax: the price as it is, whatever the setting', () async {
          await openTill(inclusive: inclusive);
          await ring(mixedTenPercentOff);
          expect(shown().taxEnabled, isFalse, reason: 'the till opens untaxed');
          expect(shown().total, 180);
          expect(
              await checkout().processPayment(method: 'cash', total: 180), isTrue,
              reason: refusal());
          final invoice = (await db.select(db.salesInvoices).get()).single;
          expect((invoice.total, invoice.tax, invoice.paid), (180, 0, 180));
        });

        test(
            'A4 invoice, prices ${inclusive ? 'with' : 'without'} tax: '
            'shown = invoice = ledger', () async {
          await openTill(inclusive: inclusive);
          final got = <String, String>{};
          final want = <String, String>{};
          for (final basket in taxBaskets) {
            final lines = [
              for (final e in basket.lines.entries)
                PicPosInvoiceLine(
                  productId: ids[e.key.code]!,
                  productName: e.key.code,
                  quantity: e.value,
                  unitPrice: e.key.price,
                  taxRate: e.key.exempt ? 0 : (e.key.rate > 0 ? e.key.rate : 16),
                  taxEnabled: !e.key.exempt,
                ),
            ];
            final form = PicPosInvoiceTotals.from(lines,
                headerDiscount: basket.discountType == 'percent'
                    ? basket.gross * basket.discount / 100
                    : basket.discount,
                kind: PicPosInvoiceKind.sales,
                pricesIncludeTax: inclusive);
            final items = [
              for (final l in lines) l.toSaveMap(PicPosInvoiceKind.sales),
            ];
            final result = await container
                .read(salesRepositoryProvider)
                .completeSalesTransaction(SaleRequest(
                  items: [
                    for (final m in items)
                      CartItemEntity(
                        productId: m['productId'] as int,
                        productName: 'dish',
                        productCode: 'dish',
                        quantity: m['quantity'] as double,
                        unitPrice: m['unitPrice'] as double,
                        taxRate: m['taxRate'] as double,
                        taxExempt: m['taxEnabled'] == false,
                      ),
                  ],
                  paymentMethod: 'cash',
                  paidAmount: form.net,
                  cashAmount: form.net,
                  discountPercent:
                      picPosSaleDiscountPercentOf(items, form.discountTotal),
                  taxEnabled: form.tax > 0,
                  taxPercent: 16,
                  pricesIncludeTax: inclusive,
                ));
            expect(result.isSuccess, isTrue, reason: result.errorMessage);
            final invoice = await invoiceOf(result.invoiceId!);
            got[basket.name] =
                'shown ${_money((total: form.net, tax: form.tax))}, invoice '
                '${_money((total: invoice.total, tax: invoice.tax))}, ledger '
                '${_money(await ledgerOf(db, invoice.id))}';
            final due = _money(basket.due(inclusive: inclusive));
            want[basket.name] = 'shown $due, invoice $due, ledger $due';
          }
          expect(got, want);
        });

        test(
            'a sale and a return in one cart, prices '
            '${inclusive ? 'with' : 'without'} tax: the cash that moves = the '
            'two documents', () async {
          await openTill(inclusive: inclusive);
          await ring(oneSteak);
          final salad20 = await container
              .read(productRepositoryProvider)
              .getProductById(ids[salad.code]!);
          cart()
            ..addReturnItem(salad20!)
            ..toggleTax(true);
          final state = shown();
          final plan = planCartSettlement(
            items: state.items,
            taxPercent: 16,
            taxEnabled: true,
            pricesIncludeTax: state.pricesIncludeTax,
          );
          final documents = inclusive ? (100.0, 20.0) : (116.0, 23.2);
          expect((plan.saleTotal, plan.returnTotal), documents);
          expect(state.total, fils(documents.$1 - documents.$2));
          expect(await checkout().processNoInvoiceReturnSettlement(plan: plan),
              isTrue,
              reason: refusal());
          final saved = await (db.select(db.salesInvoices)
                ..orderBy([(i) => OrderingTerm.asc(i.id)]))
              .get();
          expect(saved.map((i) => i.total.abs()), [documents.$1, documents.$2]);
        });
      }

      test('part cash, part card: paying the shown total is enough', () async {
        await openTill(inclusive: true);
        await ring(oneSteak);
        cart().toggleTax(true);
        expect(shown().total, 100);
        expect(
            await checkout().processPayment(
                method: 'mixed', total: 100, cashAmount: 40, bankAmount: 60),
            isTrue,
            reason: refusal());
        final invoice = (await db.select(db.salesInvoices).get()).single;
        expect((invoice.total, invoice.cashPaid, invoice.bankPaid), (100, 40, 60));
      });

      test('the setting changes while a cart is open: nothing is posted until '
          'the cashier has seen the new total', () async {
        await openTill(inclusive: false);
        await ring(oneSteak);
        cart().toggleTax(true);
        expect(shown().total, 116);

        await db.setSetting('prices_include_tax', 'true');
        expect(
            await checkout().processPayment(method: 'cash', total: 116), isFalse);
        expect(refusal(), isNotNull);
        expect(await db.select(db.salesInvoices).get(), isEmpty);
        expect(shown().total, 100);

        expect(await checkout().processPayment(method: 'cash', total: 100), isTrue,
            reason: refusal());
        final invoice = (await db.select(db.salesInvoices).get()).single;
        expect((invoice.total, invoice.paid), (100, 100));
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
