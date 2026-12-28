// PO-1: the figures a quotation form saves are the figures the main accepts
// (`enforceServerQuotationTotals`), whatever the shop's tax mode.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart' as db;
import 'package:picpos_erp/domain/entities/quotation_entity.dart';
import 'package:picpos_erp/presentation/screens/widgets/sales_invoices/quotation_save_lines.dart';
import 'package:picpos_erp/presentation/screens/widgets/sales_invoices/sales_invoice_form.dart';
import 'package:picpos_erp/presentation/screens/widgets/sales_invoices/sales_invoice_form_totals.dart';
import 'package:picpos_erp/services/api/server_document_totals.dart';

void main() {
  group('the main accepts what the form saves', () {
    late db.AppDatabase database;
    late int standard, exempt, ownRate;

    setUp(() async {
      database = db.AppDatabase.forTesting();
      await database.setSetting('tax_rate', '16');
      Future<int> product(String code, double rate) =>
          database.insertProduct(db.ProductsCompanion.insert(
              code: code, name: code, salePrice: const Value(60),
              taxRate: Value(rate)));
      standard = await product('Q-STD', 0);
      exempt = await product('Q-EXEMPT', 0);
      ownRate = await product('Q-OWN', 10);
      await database.setProductTaxExempt(exempt, true);
    });
    tearDown(() => database.close());

    for (final inclusive in const [false, true]) {
      for (final taxEnabled in const [true, false]) {
        test('inclusive=$inclusive taxEnabled=$taxEnabled, with a discount',
            () async {
          await database.setSetting('prices_include_tax', '$inclusive');
          Map<String, dynamic> line(int id, double qty, double rate) => {
                'productId': id, 'productName': 'p$id', 'quantity': qty,
                'unitPrice': 60.0, 'taxRate': rate, 'taxEnabled': taxEnabled,
              };
          final form = [
            line(standard, 2, 0),
            line(exempt, 1, 0),
            line(ownRate, 3, 10),
          ];
          // The header as the edit form computes it.
          final header = legacySalesTotals(
              items: form, discount: 25, taxEnabled: taxEnabled,
              systemTaxRate: 0.16, exemptProductIds: {exempt},
              pricesIncludeTax: inclusive);

          final saved = await quotationSaveLines(database, form, discount: 25);

          final request = <String, dynamic>{
            'subtotal': header.subtotal,
            'discount': 25.0,
            'tax': header.tax,
            'total': header.total,
            'items': [
              for (var i = 0; i < saved.items.length; i++)
                <String, dynamic>{
                  'productId': saved.items[i].productId,
                  'quantity': saved.items[i].quantity,
                  'unitPrice': saved.items[i].unitPrice,
                  'discount': saved.items[i].discountPercent,
                  'taxRate': saved.items[i].taxRate,
                  'taxAmount': saved.items[i].taxAmount,
                  'total': saved.lineTotals[i],
                },
            ],
          };
          final refusal = await enforceServerQuotationTotals(
              database, request, (m) async => m['productId'] as int);
          expect(refusal == null ? null : await refusal.readAsString(), isNull);
          expect(saved.items.map((i) => i.taxRate),
              taxEnabled ? [16, 0, 10] : [0, 0, 0]);
        });
      }
    }
  });

  testWidgets('the edit form says when its tax switch is off', (tester) async {
    tester.view.physicalSize = const Size(2400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    List<Map<String, dynamic>>? sent;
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
            editQuotation: QuotationEntity(
              id: 1, quotationNumber: 'Q-1', warehouseId: 1, userId: 1,
              quotationDate: DateTime(2026, 9, 1),
              validityDate: DateTime(2026, 9, 8), subtotal: 60, discount: 0,
              tax: 0, total: 60, status: 'draft',
              items: [
                QuotationItemEntity(
                    id: 1, quotationId: 1, productId: 1, quantity: 1,
                    unitPrice: 60, discount: 0, total: 60, taxRate: 0,
                    taxAmount: 0, productName: 'Rice'),
              ],
            ),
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
            }) async {
              sent = invoiceItems;
            },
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
            }) async {},
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.text('حفظ التعديلات'));
    await tester.pump();
    expect(sent!.single['taxEnabled'], isFalse);
  });
}
