import 'dart:math' as math;

import 'kit.dart';
import 'signature_layout.dart';
import 'specs.dart';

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
    if (!kit.showCompany(row.$1)) continue;
    kit.field(
      row.$1,
      'header',
      [companyX, row.$3, companyW, 5.2],
      label: row.$2,
      font: 8.5,
      stack: 'company',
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
    ink: kit.modern ? kit.style.accentRef : '#94A3B8',
    border: kit.modern ? 0.9 : 0.4,
    stack: 'rule',
  );
}

void pageMetadata(InvoiceKit kit) {
  final w = kit.width;
  kit.card(
    'info',
    [0, 0, w, 21.2],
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
      [3 + (i % 2) * w / 2, 2 + (i ~/ 2) * 5.6, w / 2 - 6, 5.6],
      condition: '${fields[i].token} != 0',
      stack: 'info',
      group: 'info',
      bold: i == 0,
    );
  }
}

/// Height of the party band.
double pageCustomer(InvoiceKit kit) {
  final w = kit.width;
  final party = kit.profile;
  final condition = party.partyCondition;
  final halves = party.partyHalves;
  final lines = party.partyLines.fold(0.0, (sum, l) => sum + (l.height ?? 5.5));
  final height = 8 + lines + (halves.isEmpty ? 0 : 5.5) + 2.5;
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
    [3, 1, w - 6, 7],
    label: party.partyLabel,
    font: 10,
    bold: true,
    condition: condition,
    stack: 'party',
    group: 'party',
  );
  var y = 8.0;
  for (final line in party.partyLines) {
    kit.field(
      line.token,
      'party',
      [3, y, w - 6, line.height ?? 5.5],
      label: line.label,
      condition: condition,
      stack: 'party',
      group: 'party',
    );
    y += line.height ?? 5.5;
  }
  for (var i = 0; i < halves.length; i++) {
    // Offsets run from the start side: a lone half sits under the name.
    final double x = i == 0 ? 3 : w / 2 + 3;
    kit.field(
      halves[i].token,
      'party',
      [x, y, w / 2 - 6, 5.5],
      label: halves[i].label,
      condition: condition,
      stack: 'party',
      group: 'party',
    );
  }
  return height + 3.5;
}

double pageSummary(InvoiceKit kit) {
  final w = kit.width;
  final paymentWidth = w * 0.55;
  final totalsX = w * 0.60;
  final totalsWidth = w - totalsX;
  const pitch = 5.5;
  final profile = kit.profile;
  final rows = [
    for (final row in profile.summary)
      if (!row.taxOnly || kit.tax) row,
  ];
  final summaryBottom = 9 + (rows.length - 1) * pitch + 8.5;
  final payments = profile.payments;
  final paymentBottom = payments.isEmpty
      ? 9 + (profile.signatures.isEmpty ? 0 : signatureHeight) + 3
      : 9 + payments.length * pitch + 3;
  final panelBottom = math.max(summaryBottom, paymentBottom);
  // With the tax summary under it the payment card wraps its rows (the tax
  // summary sits right below); without one it spans the panel's height.
  final cardBottom = kit.tax ? paymentBottom : panelBottom;
  final taxTop = paymentBottom.toDouble() + 2;
  // Rows that only print with a value (discount, delivery) give their slot
  // back: the panel closes on what it prints. A panel of the grand total
  // alone has nothing to give back and stays as designed.
  final summaryGroup = rows.any((r) => !r.prominent) ? 'totals' : null;
  kit.card(
    'totals',
    [totalsX, 3, totalsWidth, panelBottom - 3],
    stack: summaryGroup == null ? null : 'financial',
    group: summaryGroup,
  );
  final paymentGroup = payments.isEmpty ? null : 'payments';
  kit.card(
    'totals',
    [0, 3, paymentWidth, cardBottom - 3],
    stack: paymentGroup,
    group: paymentGroup,
  );
  kit.field(
    '',
    'totals',
    [totalsX + 2, 3.5, totalsWidth - 4, 5],
    text: profile.summaryTitle,
    bold: true,
    ink: kit.style.accentRef,
  );
  kit.field(
    '',
    'totals',
    [2, 3.5, paymentWidth - 4, 5],
    text: profile.paymentTitle,
    bold: true,
    ink: kit.style.accentRef,
    group: paymentGroup,
    tied: paymentGroup != null,
  );
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    kit.summaryRow(
      row.token,
      row.labelFor(kit),
      row.prominent ? panelBottom - 8.5 : 9 + i * pitch,
      x: totalsX,
      rowWidth: totalsWidth,
      conditional: row.conditional,
      prominent: row.prominent,
      group: summaryGroup,
    );
  }
  for (var i = 0; i < payments.length; i++) {
    kit.summaryRow(
      payments[i].token,
      payments[i].labelFor(kit),
      9 + i * pitch,
      rowWidth: paymentWidth,
      conditional: payments[i].conditional,
      stack: 'payments',
      group: 'payments',
    );
  }
  if (payments.isEmpty) {
    signatureBlock(kit, x: 3, y: 9, width: paymentWidth - 6);
  }
  if (!kit.tax) return panelBottom + 3;
  // The left column (payment card, tax summary) closes up on its own: the
  // totals panel's collapse never moves it.
  kit.card(
    'totals',
    [0, taxTop, paymentWidth, 7 + kTaxRateSlots * kTaxRatePitch],
    stack: 'payments',
    group: 'tax_summary',
  );
  kit.field(
    '',
    'totals',
    [2, taxTop + 0.5, paymentWidth - 4, 5],
    text: 'ملخص الضريبة',
    bold: true,
    stack: 'payments',
    group: 'tax_summary',
    tied: true,
  );
  kit.taxRateSlots(
    'totals',
    2,
    taxTop + 5.5,
    paymentWidth - 4,
    font: 8,
    stack: 'payments',
    group: 'tax_summary',
  );
  return math.max(panelBottom + 3, taxTop + 9 + kTaxRateSlots * kTaxRatePitch);
}

void pageFooter(InvoiceKit kit) {
  final w = kit.width;
  final textWidth = kit.profile.qr ? w * 0.82 : w;
  kit.field('', 'footer', [0, 0, w, 0.3], kind: 'line', ink: '#CBD5E1');
  kit.field('amount_in_words', 'footer', [0, 1, textWidth, 10.5], font: 8);
  footerNote(kit, [0, 12.5, textWidth, 11]);
  if (kit.profile.qr) {
    kit.field('qr_code', 'footer', [w - 26, 1, 26, 28], kind: 'qr_code');
  }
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

void footerNote(
  InvoiceKit kit,
  List<double> box, {
  String align = 'start',
  String? stack,
}) {
  final fixed = kit.profile.footerText;
  if (fixed != null) {
    kit.field(
      '',
      'footer',
      box,
      text: fixed,
      font: 8,
      align: align,
      stack: stack,
    );
    return;
  }
  kit.field(
    '',
    'footer',
    box,
    text: '{sales_invoice_footer_note}',
    font: 8,
    align: align,
    condition: 'sales_invoice_footer_note != 0',
    stack: stack,
  );
  kit.field(
    '',
    'footer',
    box,
    text: 'شكراً لتعاملكم معنا. يرجى الاحتفاظ بالفاتورة.',
    font: 8,
    align: align,
    condition: 'sales_invoice_footer_note == 0',
    stack: stack,
  );
}
