typedef TemplateJson = Map<String, dynamic>;

typedef PaperKit = ({
  String id,
  String label,
  double width,
  double height,
  double printable,
  double margin,
  bool continuous,
});

typedef StyleKit = ({String id, String name, String accent, String soft});
typedef DocumentKit = ({
  String id,
  String name,
  String category,
  String title,
  String titleEn,
});

const documents = <DocumentKit>[
  (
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
  ),
  (
    id: '80mm',
    label: '80mm',
    width: 80,
    height: 200,
    printable: 68,
    margin: 2,
    continuous: true,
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

Map<String, double> columnWidths(PaperKit paper, StyleKit style) {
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

TemplateJson tableSettings(PaperKit paper, StyleKit style) {
  final framed = style.id == 'classic' || style.id == 'tax';
  final modern = style.id == 'modern';
  return {
    'headerFontSize': 8.5,
    'columns': [
      for (final col in columnWidths(paper, style).entries)
        {
          'key': col.key,
          'labelAr': paper.continuous && col.key == 'tax'
              ? 'ضريبة'
              : columnLabels[col.key]!.$1,
          'labelEn': columnLabels[col.key]!.$2,
          'flex': col.value,
          'align': col.key == 'name' ? 'start' : 'end',
          'decimals': 3,
          'wrap': true,
          'visible': true,
        },
    ],
    'style': {
      'fontSize':
          style.id == 'compact' || (paper.continuous && style.id == 'tax')
          ? 8.0
          : 9.0,
      'headerRowHeightMm': paper.continuous ? 7 : 10,
      'rowHeightMm': style.id == 'compact' ? 5 : 7,
      'bilingualHeaders': !paper.continuous,
      'centerHeaders': true,
      'repeatHeader': true,
      'autoRowHeight': true,
      'itemLayout': paper.continuous && style.id == 'compact'
          ? 'stacked'
          : 'table',
      'cellPaddingMm': 0.7,
      'outerBorder': framed,
      'horizontalLines': !(paper.continuous && style.id == 'minimal'),
      'lineDash': paper.continuous && style.id == 'minimal'
          ? 'dashed'
          : 'solid',
      'verticalLines': framed,
      'lineWidth': framed ? 0.6 : 0.35,
      'lineColorHex': framed ? '#6B7280' : '#D1D5DB',
      'headerBackgroundHex': paper.continuous
          ? null
          : modern
          ? style.accent
          : style.soft,
      'headerTextHex': !paper.continuous && modern ? '#FFFFFF' : '#111827',
      'alternateRowHex': !paper.continuous && modern ? style.soft : null,
      'headerBottomRule': !framed,
    },
  };
}
