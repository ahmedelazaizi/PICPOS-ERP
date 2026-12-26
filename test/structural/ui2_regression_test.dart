import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String source(String path) => File('lib/$path').readAsStringSync();

void main() {
  test('voucher dialogs restrict choices by payment method', () {
    for (final path in [
      'presentation/treasury/widgets/receipt_voucher_dialog.dart',
      'presentation/treasury/widgets/payment_voucher_dialog.dart',
      'presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart',
      'presentation/treasury_picpos/widgets/payment_voucher_dialog_picpos.dart',
      'presentation/treasury_picpos/screens/voucher_form_picpos.dart',
    ]) {
      expect(source(path), contains('voucherSafesForMethod'), reason: path);
    }
  });

  test('return and shift money does not round to two digits', () {
    for (final (path, expressions) in [
      ('presentation/shift_close_picpos/widgets/picpos_close_variance_gate.dart', ['difference.abs().toStringAsFixed(2)']),
      ('presentation/pos_picpos/widgets/picpos_payment_panel_return.dart', ['returnMode.refundTotal.toStringAsFixed(2)']),
      ('presentation/pos_picpos/widgets/picpos_quick_return_lines_table.dart', ['mode.refundTotal.toStringAsFixed(2)', 'mode.unitPriceOf(line.invoiceItemId).toStringAsFixed(2)']),
    ]) {
      final text = source(path);
      for (final expression in expressions) {
        expect(text, isNot(contains(expression)), reason: path);
      }
    }
  });

  test('statement ledger exposes the existing voucher action', () {
    expect(source('presentation/party_statement_picpos/screens/party_statement_ledger_picpos.dart'), contains('openVoucher('));
  });

  test('reports obtain open remaining rather than raw subtraction', () {
    expect(source('presentation/screens/reports/purchases_report_screen.dart'), contains('getOpenRemainingForInvoices'));
    expect(source('presentation/screens/reports/sales_by_classification_report_async.dart'), contains('getOpenRemainingForInvoices'));
    expect(source('services/generators/report_generator.dart'), isNot(contains('inv.total - inv.paid')));
  });

  test('batch delete localizes refusal summary and reason', () {
    final text = source('presentation/sales_invoices_picpos/screens/sales_batch_action_bar.dart');
    expect(text, isNot(contains("arabic ? msg : 'تعذّر الحذف'")));
    expect(text, contains("tr('تعذّر الحذف')"));
  });
}
