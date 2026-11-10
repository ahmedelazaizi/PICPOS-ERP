import 'kit.dart';
import 'page_layout.dart' show pageHeader;
import 'specs.dart';

// Customer / supplier account statement, A4. Every token is one the print
// path fills (`resolvePartyStatementValue`); the ledger table uses the six
// keys of `PartyStatementSnapshot.rowMaps`. Nothing here depends on the party
// type: the role shown comes from the data (`party_role`), because the print
// path binds ONE template to `party_statement` for both roles.

const _ledgerColumns = <(String, String, String, double, String, bool)>[
  ('date', 'التاريخ', 'Date', 22, 'center', false),
  ('document', 'المستند', 'Document', 24, 'center', false),
  ('description', 'البيان', 'Description', 58, 'start', true),
  ('debit', 'مدين', 'Debit', 28, 'end', false),
  ('credit', 'دائن', 'Credit', 28, 'end', false),
  ('balance', 'الرصيد', 'Balance', 30, 'end', false),
];

/// The invoice table's look with the statement's six ledger columns.
TemplateJson ledgerTable(PaperKit paper, StyleKit style) {
  final base = tableSettings(paper, style);
  return {
    'headerFontSize': base['headerFontSize'],
    'tableKind': 'ledger',
    'columns': [
      for (final c in _ledgerColumns)
        {
          'key': c.$1,
          'labelAr': c.$2,
          'labelEn': c.$3,
          'flex': c.$4,
          'align': c.$5,
          'decimals': c.$1 == 'debit' || c.$1 == 'credit' || c.$1 == 'balance'
              ? 3
              : 0,
          'wrap': c.$6,
          'visible': true,
        },
    ],
    'style': base['style'],
  };
}

TemplateJson statementDesign(
  PaperKit paper,
  StyleKit style,
  DocumentKit document,
) {
  final kit = InvoiceKit(paper, style, document);
  pageHeader(kit);
  _period(kit);
  _party(kit);
  final totals = _totals(kit, supplier: document.id.endsWith('supplier'));
  _footer(kit);
  return kit.document({
    'header': 34,
    'info': 18.4,
    'party': 19.5,
    'details': 0,
    'totals': totals,
    'footer': 24,
  }, table: ledgerTable(paper, style));
}

void _period(InvoiceKit kit) {
  final w = kit.width;
  kit.card('info', [
    0,
    0,
    w,
    15.6,
  ], fill: kit.modern ? kit.style.softRef : '#F8FAFC');
  // `date` is the period end on a statement, so it is not offered twice.
  kit.pair('period_from', 'من تاريخ', 'info', [3, 2, w / 2 - 6, 5.6]);
  kit.pair('period_to', 'إلى تاريخ', 'info', [w / 2 + 3, 2, w / 2 - 6, 5.6]);
  kit.pair('opening_balance', 'رصيد أول المدة', 'info', [
    3,
    7.6,
    w / 2 - 6,
    5.6,
  ], bold: true);
}

void _party(InvoiceKit kit) {
  final w = kit.width;
  // The card closes up on its empty fields (an unset code leaves no blank
  // line) and is not printed at all when the party has no data; the statement
  // header around it never moves.
  kit.card('party', [0, 0, w, 16], stack: 'party', group: 'party');
  kit.field(
    'party_name',
    'party',
    [3, 1, w - 6, 7],
    label: 'الاسم',
    font: 10,
    bold: true,
    stack: 'party',
    group: 'party',
  );
  const cells = [
    ('party_role', 'النوع'),
    ('party_code', 'الرمز'),
    ('party_tax_number', 'الرقم الضريبي'),
  ];
  final cell = w / 3;
  for (var i = 0; i < cells.length; i++) {
    kit.field(
      cells[i].$1,
      'party',
      [i * cell + 3, 8, cell - 4, 5.5],
      label: cells[i].$2,
      stack: 'party',
      group: 'party',
    );
  }
}

/// Totals band height: the three balance cells, then the role-specific lines.
double _totals(InvoiceKit kit, {required bool supplier}) {
  final w = kit.width;
  const gap = 3.0;
  final cell = (w - 2 * gap) / 3;
  const cells = [
    ('total_debit', 'إجمالي المدين'),
    ('total_credit', 'إجمالي الدائن'),
    ('closing_balance', 'الرصيد الختامي'),
  ];
  for (var i = 0; i < cells.length; i++) {
    final x = i * (cell + gap);
    final closing = i == cells.length - 1;
    final ink = closing && kit.modern ? kit.style.onAccentRef : null;
    if (closing) {
      kit.field(
        '',
        'totals',
        [x, 3, cell, 14.5],
        kind: 'rect',
        fill: kit.modern ? kit.style.accentRef : kit.style.softRef,
        border: kit.modern ? 0 : 0.5,
      );
    } else {
      kit.card('totals', [x, 3, cell, 14.5]);
    }
    kit.field(
      '',
      'totals',
      [x + 2, 3.8, cell - 4, 4.3],
      text: cells[i].$2,
      font: 8.5,
      ink: ink ?? '#475569',
    );
    kit.field(
      cells[i].$1,
      'totals',
      [x + 2, 8.2, cell - 4, 7.5],
      font: 12,
      bold: true,
      ink: ink,
    );
  }
  // The role-specific lines sit in their own frame: the caller often leaves
  // them empty, and then neither the frame nor its slot is printed.
  if (supplier) {
    kit.card('totals', [0, 19.2, w, 8.1], stack: 'extras', group: 'extras');
    kit.field(
      'outstanding_papers',
      'totals',
      [3, 20.5, w - 6, 5.5],
      label: 'شيكات صادرة قائمة',
      hideZero: true,
      stack: 'extras',
      group: 'extras',
    );
    return 28;
  }
  kit.card('totals', [0, 19.2, w, 13.5], stack: 'extras', group: 'extras');
  kit.field(
    'ageing_buckets',
    'totals',
    [3, 20.5, w - 6, 5.5],
    label: 'أعمار الدين',
    stack: 'extras',
    group: 'extras',
  );
  kit.field(
    'overdue_amount',
    'totals',
    [w / 2 + 3, 26, w / 2 - 6, 5.5],
    label: 'المتأخر عن مدة السماح',
    hideZero: true,
    stack: 'extras',
    group: 'extras',
  );
  kit.field(
    'credit_limit',
    'totals',
    [3, 26, w / 2 - 6, 5.5],
    label: 'حد الائتمان',
    hideZero: true,
    stack: 'extras',
    group: 'extras',
  );
  return 34;
}

void _footer(InvoiceKit kit) {
  final w = kit.width;
  kit.field('', 'footer', [0, 0, w, 0.3], kind: 'line', ink: '#CBD5E1');
  const signatures = ['المحاسب', 'إقرار الطرف بالرصيد'];
  for (var i = 0; i < signatures.length; i++) {
    final x = i * (w / 2 + 8);
    kit.field(
      '',
      'footer',
      [x, 11, w / 2 - 8, 0.3],
      kind: 'line',
      ink: '#94A3B8',
    );
    kit.field(
      '',
      'footer',
      [x, 11.5, w / 2 - 8, 5],
      text: signatures[i],
      font: 8,
      align: 'center',
      ink: '#64748B',
    );
  }
  kit.field(
    '',
    'footer',
    [0, 18.5, w, 5],
    text: 'صفحة {page_number} من {page_count}',
    font: 8,
    align: 'center',
    ink: '#64748B',
  );
}
