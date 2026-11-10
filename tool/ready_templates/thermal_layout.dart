import 'kit.dart';
import 'page_layout.dart' show footerNote;
import 'signature_layout.dart';

/// Height of the header band: the title sits under the company lines the
/// document's print path fills.
double thermalHeader(InvoiceKit kit) {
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
    stack: 'company',
  );
  var y = 13.0;
  for (final row in [
    ('company_address', ''),
    ('company_phone', 'هاتف'),
    ('company_tax_number', 'ضريبي'),
  ]) {
    if (!kit.showCompany(row.$1)) continue;
    kit.field(
      row.$1,
      'header',
      [0, y, w, 5],
      label: row.$2,
      font: 8,
      align: 'center',
      stack: 'company',
    );
    y += 5;
  }
  final top = y + 2;
  kit.field(
    '',
    'header',
    [0, top, w, 7],
    text: kit.tax ? 'فاتورة ضريبية' : kit.documentSpec.title,
    font: kit.modern ? 12 : 11,
    bold: true,
    align: 'center',
    border: kit.minimal ? 0 : 0.6,
  );
  kit.field(
    '',
    'header',
    [0, top + 7, w, 5],
    text: kit.tax ? 'TAX INVOICE' : kit.documentSpec.titleEn,
    font: 8,
    align: 'center',
  );
  return top + 14;
}

/// Height of the info band.
double thermalMetadata(InvoiceKit kit) {
  final w = kit.width;
  final fields = kit.profile.metaThermal;
  final height = 2 + fields.length * 5.2;
  kit.card(
    'info',
    [0, 0, w, height],
    fill: '#FFFFFF',
    stack: 'info',
    group: 'info',
  );
  for (var i = 0; i < fields.length; i++) {
    final y = 1.0 + i * 5.2;
    final condition = '${fields[i].token} != 0';
    kit.field(
      '',
      'info',
      [2, y, 24, 5.2],
      text: fields[i].label,
      font: 8,
      condition: condition,
      stack: 'info',
      group: 'info',
    );
    kit.field(
      fields[i].token,
      'info',
      [28, y, w - 30, 5.2],
      text: fields[i].text,
      font: 8,
      bold: i == 0,
      align: 'end',
      condition: condition,
      stack: 'info',
      group: 'info',
    );
  }
  return height + 2;
}

/// Height of the party band.
double thermalCustomer(InvoiceKit kit) {
  final w = kit.width;
  final party = kit.profile;
  final condition = party.partyCondition;
  final height = 11.5 + party.partyRows.length * 5;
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
    [2, 1, w - 4, 10.5],
    label: party.partyLabel,
    font: 8.5,
    bold: true,
    condition: condition,
    stack: 'party',
    group: 'party',
  );
  for (var i = 0; i < party.partyRows.length; i++) {
    kit.field(
      party.partyRows[i].token,
      'party',
      [2, 11.5 + i * 5, w - 4, 5],
      label: party.partyRows[i].label,
      font: 8,
      condition: condition,
      stack: 'party',
      group: 'party',
    );
  }
  return height + 2.5;
}

double thermalSummary(InvoiceKit kit) {
  const pitch = 5.2;
  final profile = kit.profile;
  var y = 1.5;
  for (final row in profile.summary) {
    if (row.taxOnly && !kit.tax) continue;
    kit.summaryRow(
      row.token,
      row.labelFor(kit),
      y,
      pitch: pitch,
      conditional: row.conditional,
      prominent: row.prominent,
    );
    y += row.prominent ? 10 : pitch;
  }
  kit.field(
    '',
    'totals',
    [1.5, y, kit.width - 3, 5.2],
    text: profile.paymentTitle,
    bold: true,
    font: 8,
    stack: 'financial',
    group: profile.payments.isEmpty ? null : 'payments',
    tied: profile.payments.isNotEmpty,
  );
  y += 5.2;
  for (final row in profile.payments) {
    kit.summaryRow(
      row.token,
      row.labelFor(kit),
      y,
      pitch: pitch,
      conditional: row.conditional,
      group: 'payments',
    );
    y += pitch;
  }
  if (profile.payments.isEmpty) y += rollSignatures(kit, y);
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
      group: 'tax_summary',
      tied: true,
    );
    y += 5;
    kit.field(
      'tax_breakdown',
      'totals',
      [1.5, y, kit.width - 3, 16],
      font: 8,
      stack: 'financial',
      group: 'tax_summary',
    );
    y += 16;
  }
  return y + 1;
}

/// Height of the footer band.
double thermalFooter(InvoiceKit kit) {
  final w = kit.width;
  final qr = kit.profile.qr;
  footerNote(kit, [0, 2, qr ? w - 30 : w, qr ? 23 : 9]);
  if (qr) kit.field('qr_code', 'footer', [w - 26, 1, 26, 28], kind: 'qr_code');
  final pageTop = qr ? 30.0 : 12.0;
  kit.field(
    '',
    'footer',
    [0, pageTop, w, 5],
    text: 'صفحة {page_number} من {page_count}',
    font: 8,
    align: 'center',
  );
  return pageTop + 6;
}
