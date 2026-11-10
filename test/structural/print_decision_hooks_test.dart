// Every UI print entry point that awaits the templated print must surface the
// print-decision note through the ONE shared helper `showPrintDecisionIfAny`
// right after the awaited call (source scan — the screens need a full app
// harness; the helper itself is covered by test/widget/print_decision_toast_test).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// file → the awaited print call that must be followed by the helper.
const _hooks = <String, String>{
  'lib/presentation/pos/screens/pos_main_operations.dart':
      '.printInvoice(invoiceId)',
  'lib/presentation/pos/screens/pos_main_print_ops.dart':
      '.printInvoice(invoiceId)',
  'lib/presentation/pos_picpos/screens/picpos_pos_invoice_actions.dart':
      '.printInvoice(id)',
  'lib/presentation/pos_picpos/screens/picpos_pos_checkout_support.dart':
      '.printInvoice(invoiceId)',
  'lib/presentation/pos_picpos/widgets/picpos_last_invoice_dialog.dart':
      '.printInvoice(invoiceId)',
  'lib/presentation/sales_invoices_picpos/screens/sales_invoice_actions.dart':
      'printSalesInvoiceDocument(',
  'lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart':
      '.printSalesInvoiceA4(invoiceId)',
  'lib/presentation/purchases_picpos/screens/purchases_picpos_crud.dart':
      'printPurchaseInvoiceA4(',
  'lib/presentation/purchases_picpos/screens/purchases_picpos_details.dart':
      'InvoiceGenerator.printPurchaseInvoice(',
  'lib/presentation/purchase_returns_picpos/screens/purchase_returns_picpos_logic.dart':
      'InvoiceGenerator.printPurchaseInvoice(',
  'lib/presentation/sales_returns_picpos/screens/sales_returns_picpos_logic.dart':
      'InvoiceGenerator.printSalesReturnReceipt(',
};

void main() {
  _hooks.forEach((path, call) {
    test('$path shows the print decision after $call', () {
      final src = File(path).readAsStringSync();
      final at = src.indexOf(call);
      expect(at, isNonNegative, reason: 'print call not found');
      final hook = src.indexOf('showPrintDecisionIfAny(', at);
      expect(
        hook,
        greaterThan(at),
        reason: 'helper not called after the print',
      );
      // close to the call: same method, not some unrelated later spot
      expect(hook - at, lessThan(2500));
    });
  });

  test('the helper is imported where it is used (part-file hosts included)', () {
    for (final f in [
      'lib/presentation/pos/screens/pos_main_screen.dart',
      'lib/presentation/pos_picpos/screens/picpos_pos_screen.dart',
      'lib/presentation/sales_invoices_picpos/screens/sales_invoices_picpos_screen.dart',
      'lib/presentation/purchases_picpos/screens/purchases_picpos_screen.dart',
      'lib/presentation/purchase_returns_picpos/screens/purchase_returns_picpos_screen.dart',
      'lib/presentation/sales_returns_picpos/screens/sales_returns_picpos_screen.dart',
      'lib/presentation/pos_picpos/widgets/picpos_last_invoice_dialog.dart',
    ]) {
      expect(
        File(f).readAsStringSync(),
        contains('print_decision_toast.dart'),
        reason: f,
      );
    }
  });
}
