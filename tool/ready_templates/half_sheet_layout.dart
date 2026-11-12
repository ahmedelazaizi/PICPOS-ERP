import 'dart:math' as math;

import 'kit.dart';
import 'page_layout.dart' show footerNote;
import 'signature_layout.dart';
import 'specs.dart';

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
    for (final row in [
      if (!compact) ('company_name_en', ''),
      ('company_address', ''),
      ('company_phone', 'هاتف'),
      ('company_tax_number', 'ضريبي'),
    ])
      if (kit.showCompany(row.$1)) row,
  ];
  for (var i = 0; i < rows.length; i++) {
    kit.field(
      rows[i].$1,
      'header',
      [companyX, 7.2 + i * 4.6, companyW, 4.6],
      label: rows[i].$2,
      stack: 'company',
    );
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
        ? kit.style.accentRef
        : kit.minimal
        ? null
        : kit.style.softRef,
    ink: kit.modern ? kit.style.onAccentRef : null,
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
  // Never above the logo, whatever lines the company block drops.
  final bottom = math.max(7.2 + rows.length * 4.6 + 0.8, 21.8);
  kit.field(
    '',
    'header',
    [0, bottom, w, 0.4],
    kind: 'line',
    ink: kit.modern ? kit.style.accentRef : '#94A3B8',
    border: kit.modern ? 0.9 : 0.4,
    stack: 'rule',
  );
  return bottom + 1;
}

void halfSheetMetadata(InvoiceKit kit) {
  final w = kit.width;
  kit.card(
    'info',
    [0, 0, w, 17],
    fill: kit.modern ? kit.style.softRef : '#F8FAFC',
    stack: 'info',
    group: 'info',
  );
  final fields = kit.profile.meta;
  for (var i = 0; i < fields.length; i++) {
    kit.pair(
      fields[i].token,
      fields[i].label,
      'info',
      [3 + (i % 2) * w / 2, 1.2 + (i ~/ 2) * 5.2, w / 2 - 6, 5.2],
      condition: '${fields[i].token} != 0',
      stack: 'info',
      group: 'info',
      bold: i == 0,
    );
  }
}

/// Height of the party band.
double halfSheetCustomer(InvoiceKit kit) {
  final w = kit.width;
  final party = kit.profile;
  final condition = party.partyCondition;
  final halves = party.partyHalves;
  final lines = party.partyLines.fold(0.0, (sum, l) => sum + (l.height ?? 4.6));
  final height = mm(9.2 + lines + (halves.isEmpty ? 0 : 4.6) + 1);
  kit.card(
    'party',
    [0, 0, w, height],
    condition: condition,
    stack: 'party',
    group: 'party',
  );
  kit.field(
    'customer_name',
    'party',
    [3, 0.8, w - 6, 8.2],
    label: party.partyLabel,
    font: 9,
    bold: true,
    condition: condition,
    stack: 'party',
    group: 'party',
  );
  var y = 9.2;
  for (final line in party.partyLines) {
    kit.field(
      line.token,
      'party',
      [3, y, w - 6, line.height ?? 4.6],
      label: line.label,
      condition: condition,
      stack: 'party',
      group: 'party',
    );
    y = mm(y + (line.height ?? 4.6));
  }
  for (var i = 0; i < halves.length; i++) {
    // Offsets run from the start side: a lone half sits under the name.
    final double x = i == 0 ? 3 : w / 2 + 3;
    kit.field(
      halves[i].token,
      'party',
      [x, y, w / 2 - 6, 4.6],
      label: halves[i].label,
      condition: condition,
      stack: 'party',
      group: 'party',
    );
  }
  return height + 0.6;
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
  final profile = kit.profile;
  final rows = [
    for (final row in profile.summary)
      if (!row.taxOnly || kit.tax) row,
  ];
  final payments = profile.payments;
  final paymentFloor =
      first +
      (payments.isEmpty
          ? (profile.signatures.isEmpty ? 0 : signatureHeight)
          : payments.length * pitch) +
      1.5;
  final panelBottom = math.max(
    first + (rows.length - 1) * pitch + 8.5,
    paymentFloor,
  );
  final paymentBottom = kit.tax ? paymentFloor : panelBottom;
  final summaryGroup = rows.any((r) => !r.prominent) ? 'totals' : null;
  kit.card(
    'totals',
    [totalsX, 2.5, totalsWidth, panelBottom - 2.5],
    stack: summaryGroup == null ? null : 'financial',
    group: summaryGroup,
  );
  final paymentGroup = payments.isEmpty ? null : 'payments';
  kit.card(
    'totals',
    [0, 2.5, paymentWidth, paymentBottom - 2.5],
    stack: paymentGroup,
    group: paymentGroup,
  );
  kit.field(
    '',
    'totals',
    [totalsX + 2, 3, totalsWidth - 4, 4.5],
    text: profile.summaryTitle,
    bold: true,
    ink: kit.style.accentRef,
  );
  kit.field(
    '',
    'totals',
    [2, 3, paymentWidth - 4, 4.5],
    text: profile.paymentTitle,
    bold: true,
    ink: kit.style.accentRef,
    group: paymentGroup,
    tied: paymentGroup != null,
  );
  for (var i = 0; i < rows.length; i++) {
    kit.summaryRow(
      rows[i].token,
      rows[i].labelFor(kit),
      rows[i].prominent ? panelBottom - 8.5 : first + i * pitch,
      x: totalsX,
      rowWidth: totalsWidth,
      conditional: rows[i].conditional,
      prominent: rows[i].prominent,
      pitch: pitch,
      group: summaryGroup,
    );
  }
  for (var i = 0; i < payments.length; i++) {
    kit.summaryRow(
      payments[i].token,
      payments[i].labelFor(kit),
      first + i * pitch,
      rowWidth: paymentWidth,
      conditional: payments[i].conditional,
      pitch: pitch,
      stack: 'payments',
      group: 'payments',
    );
  }
  if (payments.isEmpty) {
    signatureBlock(kit, x: 3, y: first, width: paymentWidth - 6);
  }
  if (!kit.tax) return panelBottom + 2;
  final taxTop = paymentBottom + 1.5;
  kit.card(
    'totals',
    [0, taxTop, paymentWidth, 6 + kTaxRateSlots * kTaxRatePitch],
    stack: 'payments',
    group: 'tax_summary',
  );
  kit.field(
    '',
    'totals',
    [2, taxTop + 0.5, paymentWidth - 4, 4.5],
    text: 'ملخص الضريبة',
    bold: true,
    stack: 'payments',
    group: 'tax_summary',
    tied: true,
  );
  kit.taxRateSlots(
    'totals',
    2,
    taxTop + 5,
    paymentWidth - 4,
    font: 8,
    stack: 'payments',
    group: 'tax_summary',
  );
  return taxTop + 8 + kTaxRateSlots * kTaxRatePitch;
}

void halfSheetFooter(InvoiceKit kit) {
  final w = kit.width;
  final textWidth = kit.profile.qr ? w - 27 : w;
  kit.field('', 'footer', [0, 0, w, 0.3], kind: 'line', ink: '#CBD5E1');
  kit.field('amount_in_words', 'footer', [0, 1, textWidth, 9.5], font: 8);
  footerNote(kit, [0, 11, textWidth, 9]);
  if (kit.profile.qr) {
    kit.field('qr_code', 'footer', [w - 25, 1, 25, 26], kind: 'qr_code');
  }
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
