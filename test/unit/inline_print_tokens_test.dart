import 'package:flutter_test/flutter_test.dart';
import '../helpers/printing_characterization_fixture.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/domain/printing/print_values.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/paint_plan.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

final payload = PrintPayload(
  invoiceNumber: 'INV-1',
  date: DateTime(2026),
  companyName: 'Shop',
  companyAddress: '',
  companyPhone: '',
  subtotal: 10,
  discount: 0,
  tax: 0,
  deliveryFee: 0,
  total: 10,
  paid: 10,
  remaining: 0,
  customerName: 'سارة',
  cashierName: 'أحمد',
);

void main() {
  test(
    'free text resolves invoice tokens without standalone field elements',
    () {
      const note = TemplateElement(
        id: 'note',
        contentKey: '',
        xMm: 0,
        yMm: 0,
        wMm: 100,
        hMm: 10,
        labelAr: 'شكراً {customer_name} — الكاشير {cashier_name} {unknown}',
      );
      const doc = TemplateDocument(
        paper: PaperSpec(widthMm: 120, heightMm: 90, margins: MarginsMm.all(2)),
        bands: [
          TemplateBand(id: BandId.info, heightMm: 10, elements: [note]),
        ],
      );
      final values = TemplateRenderPipeline.buildValues(doc, payload);
      expect(values['customer_name'], 'سارة');
      expect(values['cashier_name'], 'أحمد');
      final pages = LayoutEngine.paginate(
        document: doc,
        rows: [],
        values: values,
      );
      expect(
        planPage(pages.single).single.text,
        'شكراً سارة — الكاشير أحمد {unknown}',
      );
    },
  );

  test('inline shift token cannot erase an earlier resolved field', () {
    const doc = TemplateDocument(
      paper: PaperSpec(widthMm: 120, heightMm: 90, margins: MarginsMm.all(2)),
      bands: [
        TemplateBand(
          id: BandId.info,
          heightMm: 10,
          elements: [
            TemplateElement(
              id: 'cash',
              contentKey: 'shift_system_cash',
              xMm: 0,
              yMm: 0,
              wMm: 100,
              hMm: 5,
            ),
            TemplateElement(
              id: 'note',
              contentKey: '',
              xMm: 0,
              yMm: 5,
              wMm: 100,
              hMm: 5,
              labelAr: 'نقد {shift_system_cash}',
            ),
          ],
        ),
      ],
    );
    final values = TemplateRenderPipeline.buildValues(
      doc,
      payload,
      shift: kFixtureShift,
    );
    expect(values['shift_system_cash'], '3120.50');
    final ops = planPage(
      LayoutEngine.paginate(document: doc, rows: [], values: values).single,
    );
    expect(ops.map((op) => op.text), ['3120.50', 'نقد 3120.50']);
  });

  test(
    'shop name can follow the item table instead of occupying a mandatory header',
    () {
      const doc = TemplateDocument(
        paper: PaperSpec(widthMm: 120, heightMm: 90, margins: MarginsMm.all(2)),
        bands: [
          TemplateBand(id: BandId.details, heightMm: 0, growsWithData: true),
          TemplateBand(
            id: BandId.totals,
            heightMm: 10,
            elements: [
              TemplateElement(
                id: 'last',
                contentKey: 'company_name',
                xMm: 0,
                yMm: 0,
                wMm: 100,
                hMm: 10,
              ),
            ],
          ),
        ],
        table: TableSpec(
          columns: [TableColumn(key: 'name', labelAr: 'الصنف')],
        ),
      );
      final page = LayoutEngine.paginate(
        document: doc,
        rows: [
          ['Item'],
        ],
        values: {'company_name': 'Shop'},
      ).single;
      expect(page.elements.single.contentKey, 'company_name');
      expect(
        page.elements.single.yMm,
        greaterThanOrEqualTo(
          page.tables.single.yMm + page.tables.single.totalHeightMm,
        ),
      );
    },
  );

  for (final dash in ['solid', 'dashed', 'dotted']) {
    test('$dash separator keeps its chosen stroke through layout', () {
      final box = ElementBoxStyle.fromStorage(
        extraStyles: '{"strokePt":2,"dash":"$dash"}',
      );
      final doc = TemplateDocument(
        paper: const PaperSpec(
          widthMm: 120,
          heightMm: 90,
          margins: MarginsMm.all(2),
        ),
        bands: [
          TemplateBand(
            id: BandId.info,
            heightMm: 5,
            elements: [
              TemplateElement(
                id: 'rule',
                contentKey: '',
                xMm: 0,
                yMm: 0,
                wMm: 100,
                hMm: 5,
                kind: ElementKind.line,
                boxStyle: box,
              ),
            ],
          ),
        ],
      );
      final op = planPage(
        LayoutEngine.paginate(document: doc, rows: []).single,
      ).single;
      expect(op.kind, PaintKind.line);
      expect(op.strokeWidth, 2);
      expect(op.lineDash, dash);
    });
  }
}
