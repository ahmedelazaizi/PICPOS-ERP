import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/domain/printing/template_edits.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/paint_plan.dart';

void main() {
  test(
    'divider resize remains feasible after numeric widths compress its neighbours',
    () {
      const initial = TemplateDocument(
        paper: PaperSpec(
          widthMm: 100,
          heightMm: 120,
          margins: MarginsMm.all(5),
        ),
        bands: [],
        table: TableSpec(
          columns: [
            TableColumn(key: 'index', labelAr: 'م'),
            TableColumn(key: 'name', labelAr: 'الصنف'),
            TableColumn(key: 'total', labelAr: 'الإجمالي'),
          ],
        ),
      );
      final compressed = setColumnWidth(initial, 'total', 89);
      final resized = resizeColumnBoundary(
        compressed,
        leftKey: 'index',
        rightKey: 'name',
        deltaFlex: 1,
      );
      expect(
        resized.table!.columns.take(2).every((column) => column.flex > 0),
        isTrue,
      );
      expect(
        resized.table!.columns.fold<double>(0, (sum, c) => sum + c.flex),
        closeTo(3, 0.00001),
      );
      expect(
        resized.table!.columns.last.flex,
        compressed.table!.columns.last.flex,
      );
    },
  );

  for (final direction in PaintDirection.values) {
    test(
      '$direction edited column order, widths and alignment reach printed headers and cells',
      () {
        const initial = TemplateDocument(
          paper: PaperSpec(
            widthMm: 130,
            heightMm: 180,
            margins: MarginsMm.all(5),
          ),
          bands: [
            TemplateBand(id: BandId.details, heightMm: 40, growsWithData: true),
          ],
          table: TableSpec(
            columns: [
              TableColumn(key: 'name', labelAr: 'الصنف', flex: 3),
              TableColumn(key: 'total', labelAr: 'الإجمالي', flex: 1),
            ],
          ),
        );
        final resized = setColumnWidth(
          editColumn(initial, 'total', align: ColumnAlign.end),
          'total',
          40,
        );
        final edited = moveColumn(resized, 'total', -1);
        final page = LayoutEngine.paginate(
          document: edited,
          rows: const [
            ['25', 'منتج'],
          ],
        ).single;
        final ops = planPage(page, direction: direction);
        final headers = ops
            .where((op) => op.kind == PaintKind.tableHeader)
            .toList();
        final cells = ops
            .where((op) => op.kind == PaintKind.tableCell)
            .toList();
        expect(headers.map((op) => op.text), ['الإجمالي', 'الصنف']);
        expect(cells.map((op) => op.text), ['25', 'منتج']);
        expect(headers.first.widthMm, closeTo(40, 0.001));
        expect(headers.last.widthMm, closeTo(80, 0.001));
        expect(cells.first.widthMm, headers.first.widthMm);
        expect(headers.first.align, TextAlignSpec.end);
        expect(cells.first.align, TextAlignSpec.end);
        expect(
          headers.first.leftMm,
          closeTo(direction == PaintDirection.rtl ? 85 : 5, 1e-9),
        );
        expect(
          headers.last.leftMm,
          closeTo(direction == PaintDirection.rtl ? 5 : 45, 1e-9),
        );
      },
    );
  }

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
