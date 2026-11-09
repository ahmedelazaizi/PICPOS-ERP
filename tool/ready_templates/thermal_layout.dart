import 'kit.dart';
import 'page_layout.dart' show footerNote;

void thermalHeader(InvoiceKit kit) {
  final w = kit.width;
  kit.logo([0, 0, 13, 13]);
  kit.field(
    'company_name',
    'header',
    [16, 0, w - 16, 8],
    font: 12,
    bold: true,
    align: 'center',
  );
  kit.field(
    'company_name_en',
    'header',
    [16, 8, w - 16, 5],
    font: 8,
    align: 'center',
  );
  for (final row in [
    ('company_address', '', 13.0),
    ('company_phone', 'هاتف', 18.0),
    ('company_tax_number', 'ضريبي', 23.0),
  ]) {
    kit.field(
      row.$1,
      'header',
      [0, row.$3, w, 5],
      label: row.$2,
      font: 8,
      align: 'center',
    );
  }
  kit.field(
    '',
    'header',
    [0, 30, w, 7],
    text: kit.tax ? 'فاتورة ضريبية' : kit.documentSpec.title,
    font: kit.modern ? 12 : 11,
    bold: true,
    align: 'center',
    border: kit.minimal ? 0 : 0.6,
  );
  kit.field(
    '',
    'header',
    [0, 37, w, 5],
    text: kit.tax ? 'TAX INVOICE' : kit.documentSpec.titleEn,
    font: 8,
    align: 'center',
  );
}

void thermalMetadata(InvoiceKit kit) {
  final w = kit.width;
  kit.card('info', [0, 0, w, 28], fill: '#FFFFFF');
  const fields = [
    ('invoice_number', 'رقم الفاتورة'),
    ('date', 'التاريخ'),
    ('cashier_name', 'الكاشير'),
    ('sale_type', 'نوع البيع'),
    ('payment_method', 'طريقة الدفع'),
  ];
  for (var i = 0; i < fields.length; i++) {
    final y = 1.0 + i * 5.2;
    kit.field('', 'info', [2, y, 24, 5.2], text: fields[i].$2, font: 8);
    kit.field(
      fields[i].$1,
      'info',
      [28, y, w - 30, 5.2],
      text: i == 1 ? '{date}  {time}' : null,
      font: 8,
      bold: i == 0,
      align: 'end',
    );
  }
}

void thermalCustomer(InvoiceKit kit) {
  final w = kit.width;
  const condition = 'customer_name != عميل نقدي';
  kit.card('party', [0, 0, w, 26.5], fill: '#FFFFFF', condition: condition);
  kit.field(
    'customer_name',
    'party',
    [2, 1, w - 4, 10.5],
    label: 'العميل',
    font: 8.5,
    bold: true,
    condition: condition,
  );
  for (final row in [
    ('customer_phone', 'هاتف', 11.5),
    ('customer_address', 'العنوان', 16.5),
    ('customer_tax_number', 'ضريبي', 21.5),
  ]) {
    kit.field(
      row.$1,
      'party',
      [2, row.$3, w - 4, 5],
      label: row.$2,
      font: 8,
      condition: condition,
    );
  }
}

double thermalSummary(InvoiceKit kit) {
  const pitch = 5.2;
  var y = 1.5;
  for (final row in [
    ('subtotal', 'المجموع الفرعي'),
    ('discount', 'الخصم'),
    if (kit.tax) ('taxable_amount', 'الخاضع للضريبة'),
    ('tax_amount', 'ضريبة المبيعات'),
    ('delivery_fee', 'التوصيل'),
    ('total', 'الإجمالي'),
  ]) {
    kit.summaryRow(
      row.$1,
      row.$2,
      y,
      pitch: pitch,
      conditional: row.$1 == 'discount' || row.$1 == 'delivery_fee',
      prominent: row.$1 == 'total',
    );
    y += row.$1 == 'total' ? 10 : pitch;
  }
  kit.field(
    '',
    'totals',
    [1.5, y, kit.width - 3, 5.2],
    text: 'تفاصيل الدفع',
    bold: true,
    font: 8,
    stack: 'financial',
  );
  y += 5.2;
  for (final row in [
    ('cash_paid', 'نقداً'),
    ('bank_paid', 'بنك / بطاقة'),
    ('paid_total', 'المدفوع'),
    ('remaining', 'المتبقي'),
    ('change', 'الباقي للعميل'),
  ]) {
    kit.summaryRow(row.$1, row.$2, y, pitch: pitch, conditional: true);
    y += pitch;
  }
  if (kit.tax) {
    y += 1;
    kit.field(
      'amount_in_words',
      'totals',
      [1.5, y, kit.width - 3, 15],
      font: 8,
      stack: 'financial',
    );
    y += 16;
    kit.field(
      '',
      'totals',
      [1.5, y, kit.width - 3, 5],
      text: 'ملخص الضريبة',
      font: 8,
      bold: true,
      stack: 'financial',
    );
    y += 5;
    kit.field(
      'tax_breakdown',
      'totals',
      [1.5, y, kit.width - 3, 16],
      font: 8,
      stack: 'financial',
    );
    y += 16;
  }
  return y + 1;
}

void thermalFooter(InvoiceKit kit) {
  final w = kit.width;
  footerNote(kit, [0, 2, w - 30, 23]);
  kit.field('qr_code', 'footer', [w - 26, 1, 26, 28], kind: 'qr_code');
  kit.field(
    '',
    'footer',
    [0, 30, w, 5],
    text: 'صفحة {page_number} من {page_count}',
    font: 8,
    align: 'center',
  );
}
