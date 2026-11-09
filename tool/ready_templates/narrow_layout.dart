import 'kit.dart';
import 'page_layout.dart' show footerNote;

// 58 mm roll (46 mm printable): single column, short labels, 8 pt body.
// Every box stays inside the 46 mm so the ~1 mm per side the head cannot
// reach is never used.

const _pitch = 4.9;

/// Space kept below a card so neighbouring cards never touch.
const _cardGap = 1.5;

/// Height of the header band.
double narrowHeader(InvoiceKit kit) {
  final w = kit.width;
  final compact = kit.style.id == 'compact';
  final logoW = compact ? 10.0 : 14.0;
  final logoH = compact ? 8.0 : 12.0;
  kit.logo([(w - logoW) / 2, 0, logoW, logoH]);
  var y = logoH + 0.8;
  kit.field(
    'company_name',
    'header',
    [0, y, w, 6.5],
    font: 11,
    bold: true,
    align: 'center',
  );
  y += 6.7;
  for (final row in [
    if (!compact) ('company_name_en', ''),
    ('company_address', ''),
    ('company_phone', 'هاتف'),
    ('company_tax_number', 'ضريبي'),
  ]) {
    kit.field(
      row.$1,
      'header',
      [0, y, w, 4.6],
      label: row.$2,
      font: 8,
      align: 'center',
    );
    y += 4.6;
  }
  y += 1.2;
  kit.field(
    '',
    'header',
    [0, y, w, 6.5],
    text: kit.tax ? 'فاتورة ضريبية' : kit.documentSpec.title,
    font: 10,
    bold: true,
    align: 'center',
    border: kit.minimal ? 0 : 0.6,
  );
  y += 6.5;
  if (compact) return y + 1;
  kit.field(
    '',
    'header',
    [0, y, w, 4.5],
    text: kit.tax ? 'TAX INVOICE' : kit.documentSpec.titleEn,
    align: 'center',
  );
  return y + 5.5;
}

/// Height of the info band.
double narrowMetadata(InvoiceKit kit) {
  final w = kit.width;
  final rows = [
    ('invoice_number', 'الفاتورة', null),
    ('date', 'التاريخ', '{date}  {time}'),
    if (kit.style.id != 'compact') ('cashier_name', 'الكاشير', null),
    ('payment_method', 'الدفع', null),
  ];
  final height = 2 + rows.length * _pitch;
  kit.card('info', [0, 0, w, height], fill: '#FFFFFF');
  for (var i = 0; i < rows.length; i++) {
    final y = 1 + i * _pitch;
    kit.field('', 'info', [1.5, y, 13, _pitch], text: rows[i].$2, font: 8);
    kit.field(
      rows[i].$1,
      'info',
      [15.5, y, w - 17, _pitch],
      text: rows[i].$3,
      font: 8,
      bold: i == 0,
      align: 'end',
    );
  }
  return height + _cardGap;
}

/// Height of the party band.
double narrowCustomer(InvoiceKit kit) {
  final w = kit.width;
  final compact = kit.style.id == 'compact';
  const condition = 'customer_name != عميل نقدي';
  final rows = [
    ('customer_phone', 'هاتف', _pitch),
    if (!compact) ('customer_tax_number', 'ضريبي', _pitch),
    if (!compact) ('customer_address', 'العنوان', 8.4),
  ];
  // The name box holds three lines: a 70-character company name wraps to
  // three at 8 pt on 43 mm.
  final height = 16.0 + rows.fold(0.0, (sum, row) => sum + row.$3);
  kit.card('party', [0, 0, w, height], fill: '#FFFFFF', condition: condition);
  kit.field(
    'customer_name',
    'party',
    [1.5, 1, w - 3, 14],
    label: 'العميل',
    font: 8,
    bold: true,
    condition: condition,
  );
  var y = 15.0;
  for (final row in rows) {
    kit.field(
      row.$1,
      'party',
      [1.5, y, w - 3, row.$3],
      label: row.$2,
      font: 8,
      condition: condition,
    );
    y += row.$3;
  }
  return height + _cardGap;
}

/// Height of the totals band.
double narrowSummary(InvoiceKit kit) {
  var y = 1.5;
  for (final row in [
    ('subtotal', 'الفرعي'),
    ('discount', 'الخصم'),
    if (kit.tax) ('taxable_amount', 'الخاضع'),
    ('tax_amount', 'الضريبة'),
    ('delivery_fee', 'التوصيل'),
    ('total', 'الإجمالي'),
  ]) {
    kit.summaryRow(
      row.$1,
      row.$2,
      y,
      pitch: _pitch,
      conditional: row.$1 == 'discount' || row.$1 == 'delivery_fee',
      prominent: row.$1 == 'total',
    );
    y += row.$1 == 'total' ? 10 : _pitch;
  }
  kit.field(
    '',
    'totals',
    [1.5, y, kit.width - 3, _pitch],
    text: 'تفاصيل الدفع',
    bold: true,
    stack: 'financial',
  );
  y += _pitch;
  for (final row in [
    ('cash_paid', 'نقداً'),
    ('bank_paid', 'بنك'),
    ('paid_total', 'المدفوع'),
    ('remaining', 'المتبقي'),
    ('change', 'الباقي'),
  ]) {
    kit.summaryRow(row.$1, row.$2, y, pitch: _pitch, conditional: true);
    y += _pitch;
  }
  if (!kit.tax) return y + 1;
  y += 3;
  kit.field(
    '',
    'totals',
    [1.5, y, kit.width - 3, _pitch],
    text: 'ملخص الضريبة',
    bold: true,
    stack: 'financial',
  );
  y += _pitch;
  kit.field('tax_breakdown', 'totals', [
    1.5,
    y,
    kit.width - 3,
    16,
  ], stack: 'financial');
  return y + 17;
}

/// Height of the footer band.
double narrowFooter(InvoiceKit kit) {
  final w = kit.width;
  final compact = kit.style.id == 'compact';
  kit.field(
    'amount_in_words',
    'footer',
    [0, 1.5, w, 13.5],
    align: 'center',
    font: 8,
  );
  footerNote(kit, [0, 15.5, w, 9], align: 'center');
  final qr = compact ? 22.0 : 26.0;
  const qrTop = 25.5;
  kit.field('qr_code', 'footer', [
    (w - qr) / 2,
    qrTop,
    qr,
    qr + 2,
  ], kind: 'qr_code');
  final pageTop = qrTop + qr + 2.5;
  kit.field(
    '',
    'footer',
    [0, pageTop, w, 4.5],
    text: 'صفحة {page_number} من {page_count}',
    font: 8,
    align: 'center',
  );
  return pageTop + 5;
}
