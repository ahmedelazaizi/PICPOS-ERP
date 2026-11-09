// G4 — `autoRowHeight` and `itemLayout: stacked` in the layout engine.
// Absent flags => the historic geometry, bit for bit.

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/layout_row_metrics.dart';

const _name90 =
    'جبنة رومي صبري قديمة درجة أولى معبأة بالفراغ من مزارع الدلتا الشمالية الأصلية الفاخرة جدا';

const _columns = [
  TableColumn(key: 'name', labelAr: 'الصنف', flex: 3, wrap: true),
  TableColumn(key: 'quantity', labelAr: 'الكمية', flex: 1),
  TableColumn(key: 'price', labelAr: 'السعر', flex: 1),
  TableColumn(key: 'total', labelAr: 'الإجمالي', flex: 1),
];

TemplateDocument _doc({
  required TableSpec table,
  double widthMm = 100,
  double? heightMm,
}) => TemplateDocument(
  paper: heightMm == null
      ? PaperSpec.continuous(widthMm: widthMm, margins: const MarginsMm.all(2))
      : PaperSpec(
          widthMm: widthMm,
          heightMm: heightMm,
          margins: const MarginsMm.all(2),
        ),
  bands: const [
    TemplateBand(id: BandId.details, heightMm: 0, growsWithData: true),
  ],
  table: table,
);

List<String> _row(String name) => [name, '2.00', '10.00', '20.00'];

List<PositionedRow> _rows(List<PositionedPage> pages) => [
  for (final p in pages)
    for (final t in p.tables) ...t.rows,
];

void main() {
  const base = TableSpec(columns: _columns, rowHeightMm: 6, fontSize: 9);

  group('estimateWrappedLines', () {
    test('short text is one line, a long name wraps, newline forces a break', () {
      expect(estimateWrappedLines('جبنة', 40, 9), 1);
      expect(estimateWrappedLines(_name90, 30, 9), greaterThan(3));
      expect(estimateWrappedLines('a\nb\nc', 100, 9), 3);
    });

    test('a single token wider than the box is split, never lost', () {
      expect(estimateWrappedLines('x' * 200, 20, 9), greaterThan(5));
    });

    test('narrower boxes need at least as many lines', () {
      var previous = 0;
      for (final w in [120.0, 80.0, 50.0, 30.0, 15.0]) {
        final lines = estimateWrappedLines(_name90, w, 9);
        expect(lines, greaterThanOrEqualTo(previous));
        previous = lines;
      }
    });
  });

  group('autoRowHeight', () {
    test('off (absent): every row keeps the fixed height', () {
      final rows = _rows(
        LayoutEngine.paginate(
          document: _doc(table: base),
          rows: [_row(_name90), _row('x')],
        ),
      );
      expect(rows[0].heightMm, 6);
      expect(rows[1].heightMm, 6);
    });

    test('on: a long name grows its row; a short one keeps rowHeightMm', () {
      final rows = _rows(
        LayoutEngine.paginate(
          document: _doc(table: base.copyWith(autoRowHeight: true)),
          rows: [_row(_name90), _row('x')],
        ),
      );
      expect(rows[0].heightMm, greaterThan(15));
      expect(rows[1].heightMm, 6, reason: 'min row height respected');
    });

    test('min height wins when the configured row is already taller', () {
      final rows = _rows(
        LayoutEngine.paginate(
          document: _doc(
            table: base.copyWith(autoRowHeight: true, rowHeightMm: 14),
          ),
          rows: [_row('x')],
        ),
      );
      expect(rows.single.heightMm, 14);
    });

    test('rows stay in order and never overlap; paging keeps every row', () {
      final pages = LayoutEngine.paginate(
        document: _doc(
          table: base.copyWith(autoRowHeight: true),
          widthMm: 148,
          heightMm: 210,
        ),
        rows: [
          for (var i = 0; i < 80; i++) _row(i.isEven ? _name90 : 'item $i'),
        ],
      );
      expect(pages.length, greaterThan(1));
      final rows = _rows(pages);
      expect([for (final r in rows) r.sourceIndex], List.generate(80, (i) => i));
      for (final page in pages) {
        for (final t in page.tables) {
          expect(t.headerHeightMm, greaterThan(0), reason: 'header repeats');
          var cursor = t.yMm + t.headerHeightMm;
          for (final r in t.rows) {
            expect(r.yMm, closeTo(cursor, .001));
            cursor += r.heightMm;
          }
          expect(cursor, lessThanOrEqualTo(page.heightMm - 2 + .001));
        }
      }
    });

    test('a row taller than a whole page is capped, not looped forever', () {
      final pages = LayoutEngine.paginate(
        document: _doc(
          table: base.copyWith(autoRowHeight: true, fontSize: 14),
          widthMm: 40,
          heightMm: 60,
        ),
        rows: [_row(_name90 * 4), _row('x')],
      );
      expect(_rows(pages).map((r) => r.sourceIndex), [0, 1]);
    });
  });

  group('itemLayout stacked', () {
    final stacked = base.copyWith(itemLayout: kItemLayoutStacked);

    test('uses the two-line item layout on 80 mm paper, table layout does not', () {
      final cols = [
        for (final row in _rows(
          LayoutEngine.paginate(
            document: _doc(table: base, widthMm: 72),
            rows: [_row('جبنة')],
          ),
        ))
          row.cells.length,
      ];
      final stackedCells = _rows(
        LayoutEngine.paginate(
          document: _doc(table: stacked, widthMm: 72),
          rows: [_row('جبنة')],
        ),
      ).single.cells;
      expect(cols.single, 4, reason: 'default = one cell per column');
      expect(stackedCells.map((c) => c.columnKey), [
        'name',
        'quantity_price',
        'total',
      ]);
      expect(stackedCells[1].text, contains('×'));
    });

    test('stacked + auto keeps the whole name (no ellipsis) and grows', () {
      final cells = _rows(
        LayoutEngine.paginate(
          document: _doc(
            table: stacked.copyWith(autoRowHeight: true),
            widthMm: 72,
          ),
          rows: [_row(_name90 * 2)],
        ),
      ).single.cells;
      expect(cells.first.text, _name90 * 2);
      expect(cells.first.text, isNot(contains('...')));
      expect(cells.first.cellHeightMm, greaterThan(9));
    });

    test('stacked without auto still truncates visibly (as narrow paper did)', () {
      final cells = _rows(
        LayoutEngine.paginate(
          document: _doc(table: stacked, widthMm: 72),
          rows: [_row(_name90 * 3)],
        ),
      ).single.cells;
      expect(cells.first.text, endsWith('...'));
    });
  });
}
