import 'kit.dart';
import 'page_layout.dart' show footerNote;
import 'signature_layout.dart';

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
    if (!kit.showCompany(row.$1)) continue;
    kit.field(
      row.$1,
      'header',
      [0, y, w, 4.6],
      label: row.$2,
      font: 8,
      align: 'center',
      stack: 'company',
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
  final compact = kit.style.id == 'compact';
  final rows = [
    for (final slot in kit.profile.metaNarrow)
      if (!(compact && slot.skipCompact)) slot,
  ];
  final height = 2 + rows.length * _pitch;
  kit.card(
    'info',
    [0, 0, w, height],
    fill: '#FFFFFF',
    stack: 'info',
    group: 'info',
  );
  for (var i = 0; i < rows.length; i++) {
    final y = 1 + i * _pitch;
    final condition = '${rows[i].token} != 0';
    kit.field(
      '',
      'info',
      [1.5, y, 13, _pitch],
      text: rows[i].label,
      font: 8,
      condition: condition,
      stack: 'info',
      group: 'info',
    );
    kit.field(
      rows[i].token,
      'info',
      [15.5, y, w - 17, _pitch],
      text: rows[i].text,
      font: 8,
      bold: i == 0,
      align: 'end',
      condition: condition,
      stack: 'info',
      group: 'info',
    );
  }
  return height + _cardGap;
}

/// Height of the party band.
double narrowCustomer(InvoiceKit kit) {
  final w = kit.width;
  final compact = kit.style.id == 'compact';
  final party = kit.profile;
  final condition = party.partyCondition;
  final rows = [
    for (final slot in party.partyRowsNarrow)
      if (!(compact && slot.skipCompact)) slot,
  ];
  // The name box holds three lines: a 70-character company name wraps to
  // three at 8 pt on 43 mm.
  final height =
      16.0 + rows.fold(0.0, (sum, row) => sum + (row.height ?? _pitch));
  kit.card(
    'party',
    [0, 0, w, height],
    fill: '#FFFFFF',
    condition: condition,
    stack: 'party',
    group: 'party',
  );
  kit.field(
    'customer_name',
    'party',
    [1.5, 1, w - 3, 14],
    label: party.partyLabel,
    font: 8,
    bold: true,
    condition: condition,
    stack: 'party',
    group: 'party',
  );
  var y = 15.0;
  for (final row in rows) {
    kit.field(
      row.token,
      'party',
      [1.5, y, w - 3, row.height ?? _pitch],
      label: row.label,
      font: 8,
      condition: condition,
      stack: 'party',
      group: 'party',
    );
    y += row.height ?? _pitch;
  }
  return height + _cardGap;
}

/// Height of the totals band.
double narrowSummary(InvoiceKit kit) {
  final profile = kit.profile;
  var y = 1.5;
  for (final row in profile.summary) {
    if (row.taxOnly && !kit.tax) continue;
    kit.summaryRow(
      row.token,
      row.labelFor(kit),
      y,
      pitch: _pitch,
      conditional: row.conditional,
      prominent: row.prominent,
    );
    y += row.prominent ? 10 : _pitch;
  }
  kit.field(
    '',
    'totals',
    [1.5, y, kit.width - 3, _pitch],
    text: profile.paymentTitle,
    bold: true,
    stack: 'financial',
    group: profile.payments.isEmpty ? null : 'payments',
    tied: profile.payments.isNotEmpty,
  );
  y += _pitch;
  for (final row in profile.payments) {
    kit.summaryRow(
      row.token,
      row.labelFor(kit),
      y,
      pitch: _pitch,
      conditional: row.conditional,
      group: 'payments',
    );
    y += _pitch;
  }
  if (profile.payments.isEmpty) y += rollSignatures(kit, y);
  if (!kit.tax) return y + 1;
  y += 3;
  kit.field(
    '',
    'totals',
    [1.5, y, kit.width - 3, _pitch],
    text: 'ملخص الضريبة',
    bold: true,
    stack: 'financial',
    group: 'tax_summary',
    tied: true,
  );
  y += _pitch;
  return y +
      kit.taxRateSlots(
        'totals',
        1.5,
        y,
        kit.width - 3,
        stack: 'financial',
        group: 'tax_summary',
      ) +
      1;
}

/// Height of the footer band.
double narrowFooter(InvoiceKit kit) {
  final w = kit.width;
  final compact = kit.style.id == 'compact';
  final withQr = kit.profile.qr;
  kit.field(
    'amount_in_words',
    'footer',
    [0, 1.5, w, 13.5],
    align: 'center',
    font: 8,
    stack: 'footer',
  );
  footerNote(kit, [0, 15.5, w, 9], align: 'center', stack: 'footer');
  final qr = compact ? 22.0 : 26.0;
  const qrTop = 25.5;
  if (withQr) {
    kit.field('qr_code', 'footer', [
      (w - qr) / 2,
      qrTop,
      qr,
      qr + 2,
    ], kind: 'qr_code');
  }
  final pageTop = withQr ? qrTop + qr + 2.5 : qrTop;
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
