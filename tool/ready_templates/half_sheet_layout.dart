import 'kit.dart';
import 'page_layout.dart' show footerNote;

// A5 portrait (134 mm printable): the A4 blocks on a tighter grid.

/// Height of the header band; the company block is one line shorter without
/// the English name line (compact).
double halfSheetHeader(InvoiceKit kit) {
  final w = kit.width;
  final compact = kit.style.id == 'compact';
  kit.logo([0, 0.5, 20, 20]);
  const companyX = 23.0;
  const companyW = 66.0;
  kit.field(
    'company_name',
    'header',
    [companyX, 0, companyW, 7],
    font: 13,
    bold: true,
  );
  final rows = [
    if (!compact) ('company_name_en', ''),
    ('company_address', ''),
    ('company_phone', 'هاتف'),
    ('company_tax_number', 'ضريبي'),
  ];
  for (var i = 0; i < rows.length; i++) {
    kit.field(rows[i].$1, 'header', [
      companyX,
      7.2 + i * 4.6,
      companyW,
      4.6,
    ], label: rows[i].$2);
  }
  const titleX = 92.0;
  final titleW = w - titleX;
  kit.field(
    '',
    'header',
    [titleX, 0.5, titleW, 10],
    text: kit.tax ? 'فاتورة ضريبية' : kit.documentSpec.title,
    font: kit.minimal ? 15 : 14,
    bold: true,
    align: 'center',
    fill: kit.modern
        ? kit.style.accent
        : kit.minimal
        ? null
        : kit.style.soft,
    ink: kit.modern ? '#FFFFFF' : null,
    border: kit.style.id == 'classic' ? 0.5 : 0,
  );
  kit.field(
    '',
    'header',
    [titleX, 11.5, titleW, 4.6],
    text: kit.tax ? 'TAX INVOICE' : kit.documentSpec.titleEn,
    align: 'center',
    ink: '#64748B',
  );
  final bottom = 7.2 + rows.length * 4.6 + 0.8;
  kit.field(
    '',
    'header',
    [0, bottom, w, 0.4],
    kind: 'line',
    ink: kit.modern ? kit.style.accent : '#94A3B8',
    border: kit.modern ? 0.9 : 0.4,
  );
  return bottom + 1;
}

void halfSheetMetadata(InvoiceKit kit) {
  final w = kit.width;
  kit.card('info', [
    0,
    0,
    w,
    17,
  ], fill: kit.modern ? kit.style.soft : '#F8FAFC');
  const fields = [
    ('invoice_number', 'رقم الفاتورة'),
    ('date', 'التاريخ'),
    ('cashier_name', 'الكاشير'),
    ('time', 'الوقت'),
    ('sale_type', 'نوع البيع'),
    ('payment_method', 'طريقة الدفع'),
  ];
  for (var i = 0; i < fields.length; i++) {
    kit.pair(
      fields[i].$1,
      fields[i].$2,
      'info',
      [3 + (i % 2) * w / 2, 1.2 + (i ~/ 2) * 5.2, w / 2 - 6, 5.2],
      condition: '${fields[i].$1} != 0',
      bold: i == 0,
    );
  }
}

void halfSheetCustomer(InvoiceKit kit) {
  final w = kit.width;
  const condition = 'customer_name != عميل نقدي';
  kit.card('party', [0, 0, w, 19.4], condition: condition);
  kit.field(
    'customer_name',
    'party',
    [3, 0.8, w - 6, 8.2],
    label: 'العميل',
    font: 9,
    bold: true,
    condition: condition,
  );
  kit.field(
    'customer_address',
    'party',
    [3, 9.2, w - 6, 4.6],
    label: 'العنوان',
    condition: condition,
  );
  kit.field(
    'customer_phone',
    'party',
    [3, 13.8, w / 2 - 6, 4.6],
    label: 'هاتف',
    condition: condition,
  );
  kit.field(
    'customer_tax_number',
    'party',
    [w / 2 + 3, 13.8, w / 2 - 6, 4.6],
    label: 'الرقم الضريبي',
    condition: condition,
  );
}

/// Height of the totals band: totals panel to the end, payment card to the
/// start, and under it the tax summary for the tax style.
double halfSheetSummary(InvoiceKit kit) {
  final w = kit.width;
  final paymentWidth = w * 0.47;
  final totalsX = w * 0.50;
  final totalsWidth = w - totalsX;
  const pitch = 5.0;
  const first = 8.0;
  final rows = [
    ('subtotal', 'المجموع الفرعي'),
    ('discount', 'الخصم'),
    if (kit.tax) ('taxable_amount', 'الخاضع للضريبة'),
    ('tax_amount', 'ضريبة المبيعات'),
    ('delivery_fee', 'التوصيل'),
    ('total', 'الإجمالي المستحق'),
  ];
  final panelBottom = first + (rows.length - 1) * pitch + 8.5;
  final paymentBottom = kit.tax ? first + 5 * pitch + 1.5 : panelBottom;
  kit.card('totals', [totalsX, 2.5, totalsWidth, panelBottom - 2.5]);
  kit.card('totals', [0, 2.5, paymentWidth, paymentBottom - 2.5]);
  kit.field(
    '',
    'totals',
    [totalsX + 2, 3, totalsWidth - 4, 4.5],
    text: 'ملخص الفاتورة',
    bold: true,
    ink: kit.style.accent,
  );
  kit.field(
    '',
    'totals',
    [2, 3, paymentWidth - 4, 4.5],
    text: 'تفاصيل الدفع',
    bold: true,
    ink: kit.style.accent,
  );
  for (var i = 0; i < rows.length; i++) {
    kit.summaryRow(
      rows[i].$1,
      rows[i].$2,
      first + i * pitch,
      x: totalsX,
      rowWidth: totalsWidth,
      conditional: rows[i].$1 == 'discount' || rows[i].$1 == 'delivery_fee',
      prominent: rows[i].$1 == 'total',
      pitch: pitch,
    );
  }
  const payments = [
    ('cash_paid', 'نقداً'),
    ('bank_paid', 'بنك / بطاقة'),
    ('paid_total', 'المدفوع'),
    ('remaining', 'المتبقي'),
    ('change', 'الباقي للعميل'),
  ];
  for (var i = 0; i < payments.length; i++) {
    kit.summaryRow(
      payments[i].$1,
      payments[i].$2,
      first + i * pitch,
      rowWidth: paymentWidth,
      conditional: true,
      pitch: pitch,
    );
  }
  if (!kit.tax) return panelBottom + 2;
  final taxTop = paymentBottom + 1.5;
  kit.card('totals', [0, taxTop, paymentWidth, 19]);
  kit.field(
    '',
    'totals',
    [2, taxTop + 0.5, paymentWidth - 4, 4.5],
    text: 'ملخص الضريبة',
    bold: true,
  );
  kit.field('tax_breakdown', 'totals', [
    2,
    taxTop + 5,
    paymentWidth - 4,
    13.5,
  ], font: 8);
  return taxTop + 21;
}

void halfSheetFooter(InvoiceKit kit) {
  final w = kit.width;
  final textWidth = w - 27;
  kit.field('', 'footer', [0, 0, w, 0.3], kind: 'line', ink: '#CBD5E1');
  kit.field('amount_in_words', 'footer', [0, 1, textWidth, 9.5], font: 8);
  footerNote(kit, [0, 11, textWidth, 9]);
  kit.field('qr_code', 'footer', [w - 25, 1, 25, 26], kind: 'qr_code');
  kit.field(
    '',
    'footer',
    [0, 21.5, textWidth, 4.5],
    text: 'صفحة {page_number} من {page_count}',
    font: 8,
    align: 'center',
    ink: '#64748B',
  );
}
