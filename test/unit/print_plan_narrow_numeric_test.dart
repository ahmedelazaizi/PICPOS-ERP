import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/paint_plan.dart';

PositionedPage _pageWithAmountCell(
  double widthMm,
  double cellWidthMm,
  String amount,
) => PositionedPage(
  pageNumber: 1,
  pageCount: 1,
  widthMm: widthMm,
  heightMm: 100,
  elements: const [],
  tables: [
    PositionedTable(
      xMm: 0,
      yMm: 10,
      wMm: widthMm,
      headerCells: const [],
      headerHeightMm: 0,
      bilingualHeaders: false,
      headerFontSize: 8,
      cellFontSize: 8,
      rows: [
        PositionedRow(
          sourceIndex: 0,
          yMm: 10,
          heightMm: 6,
          cells: [
            PositionedCell(
              columnKey: 'total',
              xMm: 0,
              wMm: cellWidthMm,
              align: ColumnAlign.end,
              text: amount,
            ),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  test(
    '8-digit amount shrinks on narrow paper but stays unchanged on wide paper',
    () {
      final narrow = planPage(_pageWithAmountCell(50, 7, '12345678')).single;
      expect(narrow.fontSize, lessThan(8));
      expect(narrow.fontSize, closeTo(7 * 2.8346 / (8 * 0.6), 1e-6));
      expect(
        planPage(_pageWithAmountCell(50, 7, '12345678.00')).single.fontSize,
        closeTo(7 * 2.8346 / (11 * 0.6), 1e-6),
      );
      expect(
        planPage(_pageWithAmountCell(52, 7, '12345678')).single.fontSize,
        lessThan(8),
      );
      expect(
        planPage(_pageWithAmountCell(52.1, 7, '12345678')).single.fontSize,
        8,
      );
      expect(
        planPage(_pageWithAmountCell(50, 7, '1234567')).single.fontSize,
        8,
      );
      expect(
        planPage(_pageWithAmountCell(50, 7, 'ABCD1234')).single.fontSize,
        8,
      );

      for (final pageWidth in [72.0, 140.0, 202.0]) {
        expect(
          planPage(
            _pageWithAmountCell(pageWidth, 7, '12345678'),
          ).single.fontSize,
          8,
        );
      }
    },
  );
}
