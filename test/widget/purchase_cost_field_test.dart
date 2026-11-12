import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';

Widget _form({bool editable = false, double rate = 2}) => MaterialApp(
  home: Scaffold(body: PicPosInvoiceForm(
    kind: PicPosInvoiceKind.purchase, purchaseCostEditable: editable,
    entryCurrency: (id: 1, code: 'USD', symbol: '\$', localPerForeign: rate),
    parties: const [], products: const [], warehouses: const [], costCenters: const [],
    systemTaxRate: 0, invoiceNumberPreview: 'PUR-1', onCancel: () {},
    initial: const PicPosInvoiceInitial(lines: [PicPosInvoiceLine(
      productId: 1, productName: 'Item', quantity: 1, unitPrice: 30)]),
    onSave: ({required partyId, required supplierInvoiceNumber, required date,
      required subtotal, required discount, required tax, required net, required paid,
      required notes, required items, required warehouseId, required costCenterId,
      required paymentMethod, required printAfterSave, required sourceOrderId}) async {},
  )),
);

void main() {
  for (final allowed in [false, true]) {
    testWidgets('purchase cost editability follows permission: $allowed', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_form(editable: allowed));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byKey(const ValueKey('price_1')));
      expect(field.readOnly, !allowed);
      expect(field.controller!.text, 30.toStringAsFixed(AppConstants.decimalPlaces));
    });
  }

  testWidgets('currency change preserves the locked base purchase cost', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_form());
    await tester.pumpAndSettle();
    await tester.pumpWidget(_form(rate: 4));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byKey(const ValueKey('price_1')));
    expect(field.readOnly, isTrue);
    expect(field.controller!.text, 15.toStringAsFixed(AppConstants.decimalPlaces));
    expect(tester.takeException(), isNull);
  });
}
