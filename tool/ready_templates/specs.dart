import 'profiles.dart';

typedef TemplateJson = Map<String, dynamic>;

typedef PaperKit = ({
  String id,
  String label,
  double width,
  double height,
  double printable,
  double margin,
  bool continuous,

  /// Catalog revision in which the paper's designs were introduced.
  int since,
});

typedef StyleKit = ({String id, String name, String accent, String soft});

/// Colour roles (@accent, @accentSoft, @accentText): the modern
/// designs (the only ones with a real accent) tag every accent literal so the
/// template theme can recolour them. Their default theme
/// (InvoiceKit.defaultTheme) resolves each role to the literal the design
/// always used, so the rendered output does not change.
extension StyleRoles on StyleKit {
  bool get themed => id == 'modern';
  String get accentRef => themed ? '@accent' : accent;
  String get softRef => themed ? '@accentSoft' : soft;
  String get onAccentRef => themed ? '@accentText' : '#FFFFFF';
}

typedef DocumentKit = ({
  String id,
  String name,
  String category,
  String title,
  String titleEn,

  /// Template document type the gallery binds the design to.
  String documentType,

  /// Template `type` the real print path asks for; `null` derives it from the
  /// paper (thermal roll or A4).
  String? type,

  /// `invoice` (items table + totals) or `statement` (ledger table).
  String kind,

  /// Catalog revision in which the document's designs were introduced.
  int since,
  DocProfile profile,
});

const documents = <DocumentKit>[
  (
    documentType: 'sales_invoice',
    type: null,
    kind: 'invoice',
    since: 1,
    profile: salesProfile,
    id: 'sales',
    name: 'فاتورة بيع',
    category: 'invoice',
    title: 'فاتورة مبيعات',
    titleEn: 'SALES INVOICE',
  ),
];

const papers = <PaperKit>[
  (
    id: 'a4',
    label: 'A4',
    width: 210,
    height: 297,
    printable: 190,
    margin: 10,
    continuous: false,
    since: 1,
  ),
  (
    id: '80mm',
    label: '80mm',
    width: 80,
    height: 200,
    printable: 68,
    margin: 2,
    continuous: true,
    since: 1,
  ),
  // A5 portrait: 148 − 2 × 7 = 134 mm printable.
  (
    id: 'a5',
    label: 'A5',
    width: 148,
    height: 210,
    printable: 134,
    margin: 7,
    continuous: false,
    since: 2,
  ),
  // 58 mm roll: engine page 50 mm − 2 × 2 = 46 mm. The head prints ~48 mm, so
  // nothing sits closer than 1 mm to either edge.
  (
    id: '58mm',
    label: '58mm',
    width: 58,
    height: 200,
    printable: 46,
    margin: 2,
    continuous: true,
    since: 2,
  ),
];

const styles = <StyleKit>[
  (id: 'classic', name: 'كلاسيكي بإطار', accent: '#374151', soft: '#E5E7EB'),
  (id: 'modern', name: 'عصري بشريط لوني', accent: '#155E75', soft: '#ECFEFF'),
  (id: 'minimal', name: 'بسيط أنيق', accent: '#111827', soft: '#FFFFFF'),
  (id: 'tax', name: 'ضريبي مفصّل', accent: '#374151', soft: '#F3F4F6'),
  (id: 'compact', name: 'مضغوط', accent: '#111827', soft: '#F3F4F6'),
];

const columnLabels = <String, (String, String)>{
  'index': ('م', 'No.'),
  'code': ('الكود', 'Code'),
  'name': ('الصنف', 'Item'),
  'unit': ('الوحدة', 'Unit'),
  'quantity': ('الكمية', 'Qty'),
  'price': ('السعر', 'Price'),
  'discount': ('الخصم', 'Discount'),
  'tax': ('الضريبة', 'Tax'),
  'total': ('الإجمالي', 'Total'),
};

const thermalColumns = <String, Map<String, double>>{
  'classic': {'name': 27, 'quantity': 10, 'price': 15, 'total': 16},
  'modern': {'name': 28, 'quantity': 9, 'price': 15, 'total': 16},
  'minimal': {'name': 28, 'quantity': 9, 'price': 15, 'total': 16},
  'tax': {'name': 21, 'quantity': 9, 'price': 14, 'tax': 9, 'total': 15},
  'compact': {'name': 29, 'quantity': 10, 'price': 13, 'total': 16},
};

/// Hand-set column mm per paper (A5, 58 mm); each set sums to the printable
/// width. The 58 mm sets hold only the four columns the stacked row can show.
const fixedColumns = <String, Map<String, Map<String, double>>>{
  'a5': {
    'classic': {
      'index': 6,
      'name': 53,
      'quantity': 14,
      'price': 21,
      'discount': 16,
      'total': 24,
    },
    'tax': {
      'name': 46,
      'quantity': 13,
      'price': 21,
      'discount': 15,
      'tax': 17,
      'total': 22,
    },
    'modern': {
      'name': 52,
      'quantity': 14,
      'price': 24,
      'discount': 18,
      'total': 26,
    },
    'minimal': {'name': 66, 'quantity': 16, 'price': 24, 'total': 28},
    'compact': {
      'index': 6,
      'code': 16,
      'name': 52,
      'quantity': 14,
      'price': 20,
      'total': 26,
    },
  },
  '58mm': {
    'classic': {'name': 18, 'quantity': 8, 'price': 10, 'total': 10},
    'modern': {'name': 18, 'quantity': 8, 'price': 10, 'total': 10},
    'minimal': {'name': 18, 'quantity': 8, 'price': 10, 'total': 10},
    'tax': {'name': 18, 'quantity': 8, 'price': 10, 'total': 10},
    'compact': {'name': 18, 'quantity': 8, 'price': 10, 'total': 10},
  },
};

Map<String, double> columnWidths(PaperKit paper, StyleKit style) {
  final fixed = fixedColumns[paper.id]?[style.id];
  if (fixed != null) return fixed;
  final referenceWidth = paper.continuous ? 68.0 : 190.0;
  final widths = paper.continuous
      ? thermalColumns[style.id]!
      : switch (style.id) {
          'classic' => {
            'index': 8,
            'code': 20,
            'name': 62.0,
            'unit': 14,
            'quantity': 16,
            'price': 22,
            'discount': 18,
            'total': 30,
          },
          'tax' => {
            'index': 7,
            'code': 18,
            'name': 50.0,
            'unit': 12,
            'quantity': 14,
            'price': 20,
            'discount': 16,
            'tax': 21,
            'total': 32,
          },
          'modern' => {
            'index': 8,
            'name': 78.0,
            'quantity': 18,
            'price': 26,
            'discount': 24,
            'total': 36,
          },
          _ => {'name': 100.0, 'quantity': 20, 'price': 30, 'total': 40},
        };
  final scaled = <String, double>{};
  var remaining = paper.printable;
  for (final column in widths.entries) {
    final width = column.key == widths.keys.last
        ? remaining
        : column.value * paper.printable / referenceWidth;
    scaled[column.key] = width;
    remaining -= width;
  }
  return scaled;
}

/// [columnWidths] restricted to the document's [keep] columns; the width of a
/// dropped column goes to the item name so the table still fills the paper.
Map<String, double> documentColumnWidths(
  PaperKit paper,
  StyleKit style,
  List<String>? keep,
) {
  final all = columnWidths(paper, style);
  if (keep == null) return all;
  final kept = {
    for (final column in all.entries)
      if (keep.contains(column.key)) column.key: column.value,
  };
  final dropped =
      all.values.fold(0.0, (sum, w) => sum + w) -
      kept.values.fold(0.0, (sum, w) => sum + w);
  kept['name'] = kept['name']! + dropped;
  return kept;
}

TemplateJson tableSettings(
  PaperKit paper,
  StyleKit style, [
  DocProfile profile = salesProfile,
]) {
  final framed = style.id == 'classic' || style.id == 'tax';
  final modern = style.id == 'modern';
  final narrow = paper.continuous && paper.printable < 60;
  final halfSheet = !paper.continuous && paper.printable < 150;
  return {
    'headerFontSize': narrow || halfSheet ? 8.0 : 8.5,
    'columns': [
      for (final col in documentColumnWidths(
        paper,
        style,
        profile.columns,
      ).entries)
        {
          'key': col.key,
          'labelAr':
              profile.columnLabels[col.key]?.$1 ??
              (paper.continuous && col.key == 'tax'
                  ? 'ضريبة'
                  : columnLabels[col.key]!.$1),
          'labelEn':
              profile.columnLabels[col.key]?.$2 ?? columnLabels[col.key]!.$2,
          'flex': col.value,
          'align': col.key == 'name' ? 'start' : 'end',
          'decimals': 3,
          'wrap': true,
          'visible': true,
        },
    ],
    'style': {
      'fontSize': switch (style.id) {
        _ when narrow => 8.0,
        _ when halfSheet && style.id != 'compact' => 8.5,
        'compact' => 8.0,
        'tax' when paper.continuous => 8.0,
        _ => 9.0,
      },
      'headerRowHeightMm': paper.continuous
          ? 7
          : halfSheet
          ? 8.5
          : 10,
      'rowHeightMm': narrow || style.id == 'compact'
          ? 5
          : halfSheet
          ? 6
          : 7,
      'bilingualHeaders': !paper.continuous,
      'centerHeaders': true,
      'repeatHeader': true,
      'autoRowHeight': true,
      'itemLayout': paper.continuous && (narrow || style.id == 'compact')
          ? 'stacked'
          : 'table',
      'cellPaddingMm': 0.7,
      'outerBorder': framed,
      'horizontalLines': !(paper.continuous && style.id == 'minimal'),
      'lineDash': paper.continuous && style.id == 'minimal'
          ? 'dashed'
          : 'solid',
      // Stacked rows span the full width; a column rule would cut through them.
      'verticalLines': framed && !narrow,
      'lineWidth': framed ? 0.6 : 0.35,
      'lineColorHex': framed ? '#6B7280' : '#D1D5DB',
      'headerBackgroundHex': paper.continuous
          ? null
          : modern
          ? style.accentRef
          : style.softRef,
      'headerTextHex': !paper.continuous && modern
          ? style.onAccentRef
          : '#111827',
      'alternateRowHex': !paper.continuous && modern ? style.softRef : null,
      'headerBottomRule': !framed,
    },
  };
}
