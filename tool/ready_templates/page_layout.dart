import 'kit.dart';

void pageHeader(InvoiceKit kit) {
  final w = kit.width;
  kit.logo([0, 1, w * 24 / 190, 24]);
  final companyX = w * 29 / 190;
  final companyW = w * 98 / 190;
  kit.field(
    'company_name',
    'header',
    [companyX, 0, companyW, 9],
    font: 15,
    bold: true,
  );
  for (final row in [
    ('company_name_en', '', 9.0),
    ('company_address', '', 14.2),
    ('company_phone', 'هاتف', 19.4),
    ('company_tax_number', 'ضريبي', 24.6),
  ]) {
    kit.field(
      row.$1,
      'header',
      [companyX, row.$3, companyW, 5.2],
      label: row.$2,
      font: 8.5,
    );
  }
  final titleX = w * 132 / 190;
  final titleW = w - titleX;
  kit.field(
    '',
    'header',
    [titleX, 1, titleW, 12],
    text: kit.tax ? 'فاتورة ضريبية' : kit.documentSpec.title,
    font: kit.minimal ? 18 : 16,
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
    [titleX, 14, titleW, 5.5],
    text: kit.tax ? 'TAX INVOICE' : kit.documentSpec.titleEn,
    font: 8.5,
    align: 'center',
    ink: '#64748B',
  );
  kit.field(
    '',
    'header',
    [0, 32, w, 0.4],
    kind: 'line',
    ink: kit.modern ? kit.style.accent : '#94A3B8',
    border: kit.modern ? 0.9 : 0.4,
  );
}

void pageMetadata(InvoiceKit kit) {
  final w = kit.width;
  kit.card('info', [
    0,
    0,
    w,
    21.2,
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
      [3 + (i % 2) * w / 2, 2 + (i ~/ 2) * 5.6, w / 2 - 6, 5.6],
      condition: '${fields[i].$1} != 0',
      bold: i == 0,
    );
  }
}

void pageCustomer(InvoiceKit kit) {
  final w = kit.width;
  const condition = 'customer_name != عميل نقدي';
  kit.card('party', [0, 0, w, 21.5], condition: condition);
  kit.field(
    'customer_name',
    'party',
    [3, 1, w - 6, 7],
    label: 'العميل',
    font: 10,
    bold: true,
    condition: condition,
  );
  kit.field(
    'customer_address',
    'party',
    [3, 8, w - 6, 5.5],
    label: 'العنوان',
    condition: condition,
  );
  kit.field(
    'customer_phone',
    'party',
    [3, 13.5, w / 2 - 6, 5.5],
    label: 'هاتف',
    condition: condition,
  );
  kit.field(
    'customer_tax_number',
    'party',
    [w / 2 + 3, 13.5, w / 2 - 6, 5.5],
    label: 'الرقم الضريبي',
    condition: condition,
  );
}

double pageSummary(InvoiceKit kit) {
  final w = kit.width;
  final paymentWidth = w * 0.55;
  final totalsX = w * 0.60;
  final totalsWidth = w - totalsX;
  const pitch = 5.5;
  final rows = [
    ('subtotal', 'المجموع الفرعي'),
    ('discount', 'الخصم'),
    if (kit.tax) ('taxable_amount', 'الخاضع للضريبة'),
    ('tax_amount', 'ضريبة المبيعات'),
    ('delivery_fee', 'التوصيل'),
    ('total', 'الإجمالي المستحق'),
  ];
  final panelBottom = 9 + (rows.length - 1) * pitch + 8.5;
  kit.card('totals', [totalsX, 3, totalsWidth, panelBottom - 3]);
  kit.card('totals', [0, 3, paymentWidth, panelBottom - 3]);
  kit.field(
    '',
    'totals',
    [totalsX + 2, 3.5, totalsWidth - 4, 5],
    text: 'ملخص الفاتورة',
    bold: true,
    ink: kit.style.accent,
  );
  kit.field(
    '',
    'totals',
    [2, 3.5, paymentWidth - 4, 5],
    text: 'تفاصيل الدفع',
    bold: true,
    ink: kit.style.accent,
  );
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    kit.summaryRow(
      row.$1,
      row.$2,
      9 + i * pitch,
      x: totalsX,
      rowWidth: totalsWidth,
      conditional: row.$1 == 'discount' || row.$1 == 'delivery_fee',
      prominent: row.$1 == 'total',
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
      9 + i * pitch,
      rowWidth: paymentWidth,
      conditional: true,
    );
  }
  if (!kit.tax) return panelBottom + 3;
  kit.card('totals', [0, panelBottom + 2, paymentWidth, 23]);
  kit.field(
    '',
    'totals',
    [2, panelBottom + 2.5, paymentWidth - 4, 5],
    text: 'ملخص الضريبة',
    bold: true,
  );
  kit.field('tax_breakdown', 'totals', [
    2,
    panelBottom + 7.5,
    paymentWidth - 4,
    16,
  ], font: 8);
  return panelBottom + 27;
}

void pageFooter(InvoiceKit kit) {
  final w = kit.width;
  final textWidth = w * 0.82;
  kit.field('', 'footer', [0, 0, w, 0.3], kind: 'line', ink: '#CBD5E1');
  kit.field('amount_in_words', 'footer', [0, 1, textWidth, 10.5], font: 8);
  footerNote(kit, [0, 12.5, textWidth, 11]);
  kit.field('qr_code', 'footer', [w - 26, 1, 26, 28], kind: 'qr_code');
  kit.field(
    '',
    'footer',
    [0, 30, w, 5],
    text: 'صفحة {page_number} من {page_count}',
    font: 8,
    align: 'center',
    ink: '#64748B',
  );
}

void footerNote(InvoiceKit kit, List<double> box, {String align = 'start'}) {
  kit.field(
    '',
    'footer',
    box,
    text: '{sales_invoice_footer_note}',
    font: 8,
    align: align,
    condition: 'sales_invoice_footer_note != 0',
  );
  kit.field(
    '',
    'footer',
    box,
    text: 'شكراً لتعاملكم معنا. يرجى الاحتفاظ بالفاتورة.',
    font: 8,
    align: align,
    condition: 'sales_invoice_footer_note == 0',
  );
}
