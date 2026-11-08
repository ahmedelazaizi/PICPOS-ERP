import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/print_values.dart';

void main() {
  PrintPayload payload({
    double total = 20,
    double paid = 20,
    String? footerNote,
  }) => PrintPayload(
    invoiceNumber: 'INV-1',
    date: DateTime(2026, 11, 8),
    companyName: 'Shop',
    companyAddress: '',
    companyPhone: '',
    subtotal: total,
    discount: 0,
    tax: 0,
    deliveryFee: 0,
    total: total,
    paid: paid,
    remaining: (total - paid).clamp(0, double.infinity).toDouble(),
    cashierName: 'Ali',
    salesInvoiceFooterNote: footerNote,
    saleType: 'credit',
    cashAmount: 5,
    bankAmount: 15,
    clickAmount: 0,
    decimals: 3,
  );

  test('sales invoice footer token uses the configured note', () {
    expect(
      resolveContentValue(
        'sales_invoice_footer_note',
        payload(footerNote: 'ملاحظة ١'),
      ),
      'ملاحظة ١',
    );
    expect(
      resolveContentValue(
        'sales_invoice_footer_note',
        payload(footerNote: 'ملاحظة ٢'),
      ),
      'ملاحظة ٢',
    );
  });

  test('payment and cashier tokens resolve with JOD precision', () {
    final p = payload();
    expect(resolveContentValue('cashier_name', p), 'Ali');
    expect(resolveContentValue('cash_paid', p), '5.000');
    expect(resolveContentValue('bank_paid', p), '15.000');
    expect(resolveContentValue('click_paid', p), '0.000');
    expect(resolveContentValue('paid_total', p), '20.000');
    expect(resolveContentValue('remaining', p), '0.000');
    expect(
      resolveContentValue('payment_breakdown', p),
      'نقدي: 5.000 | بنك: 15.000',
    );
    expect(resolveContentValue('sale_type', p), 'آجل');
  });

  test(
    'remaining and change never alias when invoice is under or overpaid',
    () {
      final underpaid = payload(total: 20, paid: 15);
      expect(resolveContentValue('remaining', underpaid), '5.000');
      expect(resolveContentValue('change', underpaid), '0.000');

      final overpaid = payload(total: 20, paid: 25);
      expect(resolveContentValue('remaining', overpaid), '0.000');
      expect(resolveContentValue('change', overpaid), '5.000');
    },
  );
}
