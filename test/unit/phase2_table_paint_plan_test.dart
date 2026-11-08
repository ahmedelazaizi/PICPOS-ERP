import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/paint_plan.dart';

void main() {
  test('static Arabic text is retained by the paint plan', () {
    const document = TemplateDocument(
      paper: PaperSpec(widthMm: 100, heightMm: 120, margins: MarginsMm.all(5)),
      bands: [
        TemplateBand(
          id: BandId.footer,
          heightMm: 12,
          elements: [
            TemplateElement(
              id: 'footer-note',
              contentKey: '',
              xMm: 0,
              yMm: 0,
              wMm: 80,
              hMm: 8,
              labelAr: 'البضاعة المباعة لا ترد ولا تستبدل',
              fontSize: 12,
              bold: true,
              align: TextAlignSpec.center,
              colorHex: '#123456',
            ),
          ],
        ),
      ],
    );
    final page = LayoutEngine.paginate(
      document: document,
      rows: const [],
    ).single;
    final text = planPage(page).single;

    expect(text.text, 'البضاعة المباعة لا ترد ولا تستبدل');
    expect(text.fontSize, 12);
    expect(text.bold, isTrue);
    expect(text.align, TextAlignSpec.center);
    expect(text.colorHex, '#123456');
  });

  test('table grid and font/row sizing reach paint plan', () {
    const document = TemplateDocument(
      paper: PaperSpec(widthMm: 120, heightMm: 180, margins: MarginsMm.all(5)),
      bands: [
        TemplateBand(id: BandId.details, heightMm: 40, growsWithData: true),
      ],
      table: TableSpec(
        columns: [
          TableColumn(key: 'name', labelAr: 'الصنف', flex: 2),
          TableColumn(key: 'total', labelAr: 'الإجمالي'),
        ],
        fontSize: 7,
        headerFontSize: 11,
        rowHeightMm: 9,
        outerBorder: true,
        horizontalLines: true,
        verticalLines: true,
        lineColorHex: '#123456',
        headerBackgroundHex: '#EEEEEE',
      ),
    );

    final pages = LayoutEngine.paginate(
      document: document,
      rows: const [
        <String>['منتج', '10.000'],
      ],
    );
    final ops = planPage(pages.single);
    final header = ops.firstWhere((op) => op.kind == PaintKind.tableHeader);
    final cell = ops.firstWhere((op) => op.kind == PaintKind.tableCell);
    final rules = ops.where((op) => op.kind == PaintKind.tableRule).toList();

    expect(header.fontSize, 11);
    expect(header.backgroundHex, '#EEEEEE');
    expect(cell.fontSize, 7);
    expect(pages.single.tables.single.rows.single.heightMm, 9);
    expect(rules.length, greaterThanOrEqualTo(5));
    expect(rules.every((op) => op.colorHex == '#123456'), isTrue);
  });

  test('table borders stay off by default for existing documents', () {
    const document = TemplateDocument(
      paper: PaperSpec(widthMm: 100, heightMm: 120, margins: MarginsMm.all(5)),
      bands: [
        TemplateBand(id: BandId.details, heightMm: 24, growsWithData: true),
      ],
      table: TableSpec(
        columns: [TableColumn(key: 'name', labelAr: 'الصنف')],
      ),
    );
    final page = LayoutEngine.paginate(
      document: document,
      rows: const [[]],
    ).single;
    expect(
      planPage(page).where((op) => op.kind == PaintKind.tableRule),
      isEmpty,
    );
  });
}
