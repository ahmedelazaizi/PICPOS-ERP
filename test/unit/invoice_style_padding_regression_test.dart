import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';

void main() {
  test('mistyped style properties do not prevent rendering readable content', () {
    final style = ElementBoxStyle.fromStorage(
      extraStyles:
          '{"fillHex":2,"borderHex":false,"radiusMm":"2","strokePt":"bad","dash":7}',
    );
    expect(style.isDefault, isTrue);
    expect(
      ElementBoxStyle.fromStorage(extraStyles: '{broken').isDefault,
      isTrue,
    );
  });

  for (final width in [50.0, 120.0]) {
    test('explicit cell padding reserves usable text height on $width mm', () {
      final table = TableSpec(
        columns: const [
          TableColumn(key: 'name', labelAr: 'الصنف', labelEn: 'Item'),
          TableColumn(key: 'quantity', labelAr: 'الكمية'),
          TableColumn(key: 'price', labelAr: 'السعر'),
          TableColumn(key: 'total', labelAr: 'الإجمالي'),
        ],
        bilingualHeaders: true,
        cellPaddingMm: 2,
      );
      final doc = TemplateDocument(
        paper: PaperSpec.continuous(
          widthMm: width,
          margins: const MarginsMm.all(2),
        ),
        bands: const [
          TemplateBand(id: BandId.details, heightMm: 0, growsWithData: true),
        ],
        table: table,
      );
      final positioned = LayoutEngine.paginate(
        document: doc,
        rows: [
          ['صنف', '1', '2', '2'],
        ],
      ).single.tables.single;
      if (width < 100) {
        expect(positioned.rows.single.heightMm, greaterThan(19));
        for (final cell in positioned.rows.single.cells) {
          expect(
            cell.cellHeightMm!,
            greaterThanOrEqualTo(table.fontSize * .3528 * 1.6 + 4),
          );
        }
      } else {
        expect(
          positioned.headerHeightMm,
          greaterThanOrEqualTo(
            bilingualHeaderHeightMm(table.headerFontSize, table.rowHeightMm) +
                4,
          ),
        );
      }
    });
  }
}
