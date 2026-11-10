// الكانفاس يرسم ما يطبعه المحرّك — لا أكثر.
//
// ثلاثةُ عطبٍ حيّةٍ على الكانفاس (لقطاتُ المختبر 2026-11-10) ولا أثرَ لها على
// الورق: «rect» نصّاً فوق الحقول، وبديلا التذييل المتنافيان في مربّعٍ واحد،
// ومفاتيحُ `cash_paid`/`bank_paid` خاماً في صفوف الدفع.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/editor_sample_values.dart';
import 'package:picpos_erp/domain/printing/print_test_scenarios.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/widgets/editor_canvas.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/widgets/editor_canvas_text.dart';
import 'package:picpos_erp/services/printing/element_visibility.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

final _t0 = DateTime.utc(2026, 1, 1);

InvoiceTemplate _template() => InvoiceTemplate(
  id: 1,
  name: 'overlap',
  type: 'a4',
  templateCategory: 'invoice',
  isDefault: false,
  paperSize: 'A4',
  paperWidth: 210,
  paperHeight: 297,
  margins: '10,10,10,10',
  defaultFont: 'Cairo',
  defaultFontSize: 10,
  isActive: true,
  layoutVersion: 2,
  createdAt: _t0,
  updatedAt: _t0,
);

InvoiceTemplateElement _el({
  required int id,
  required String type,
  String content = '',
  String? labelAr,
  String? condition,
  String band = 'footer',
  double x = 0,
  double y = 2,
  double w = 100,
  double h = 8,
}) => InvoiceTemplateElement(
  id: id,
  templateId: 1,
  elementType: type,
  content: content,
  labelAr: labelAr,
  rowIndex: 0,
  sortOrder: id,
  flexWidth: 1,
  xPosition: 0,
  yPosition: 0,
  width: 0,
  height: 0,
  textAlign: 'start',
  fontSize: 10,
  isBold: false,
  isItalic: false,
  fontColor: '#000000',
  borderWidth: 0,
  isVisible: true,
  section: band,
  bandId: band,
  condition: condition,
  xMm: x,
  yMm: y,
  wMm: w,
  hMm: h,
);

const _note = '{sales_invoice_footer_note}';
const _thanks = 'شكراً لتعاملكم معنا. يرجى الاحتفاظ بالفاتورة.';

/// The footer as the ready designs generate it: a frame, the note / thank-you
/// pair in ONE box under opposite conditions, and two payment rows.
TemplateDocument _footerDoc() => TemplateRenderPipeline.buildDocument(
  template: _template(),
  orderedElements: [
    _el(id: 1, type: 'rect', x: 0, y: 0, w: 120, h: 30),
    _el(
      id: 2,
      type: 'text',
      labelAr: _note,
      condition: 'sales_invoice_footer_note != 0',
    ),
    _el(
      id: 3,
      type: 'text',
      labelAr: _thanks,
      condition: 'sales_invoice_footer_note == 0',
    ),
    _el(id: 4, type: 'variable', content: 'cash_paid', y: 12),
    _el(id: 5, type: 'variable', content: 'bank_paid', y: 20),
  ],
  tableSettings: null,
);

Future<void> _pump(
  WidgetTester tester,
  TemplateDocument doc,
  Map<String, String> values,
) async {
  tester.view.physicalSize = const Size(1400, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  void noop2(a, b) {}
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: EditorCanvas(
          document: doc,
          values: values,
          rows: const [],
          zoom: 1,
          showGrid: false,
          selectedBand: null,
          selectedElement: null,
          onSelectBand: (_) {},
          onSelectElement: noop2,
          onSelectTable: () {},
          onMove: (a, b, c, d, {snap = true}) {},
          onResize: (a, b, c, d, e, f, {snap = true}) {},
          onResizeColumn: (a, b, c) {},
          onEditTable: ({headerRowHeightMm, rowHeightMm}) {},
          onColumnToggle: (_) {},
          onColumnMove: (a, b) {},
          onColumnEdit: (a, {align, flex, labelAr, widthMm}) {},
          onAddColumn: (_) {},
          onRemoveColumn: (_) {},
          onInteractiveEditStart: () {},
          onInteractiveEditEnd: () {},
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('a rect frame draws no text — not even its own type name', (
    tester,
  ) async {
    final doc = _footerDoc();
    final rect = doc.bands
        .expand((b) => b.elements)
        .firstWhere((e) => e.kind == ElementKind.rect);
    await _pump(tester, doc, {
      'sales_invoice_footer_note': '',
      'cash_paid': '1',
    });

    expect(find.text('rect'), findsNothing);
    expect(find.text(rect.contentKey), findsNothing);
    expect(canvasElementText(rect, const {}), '');
    // the frame itself is still on the canvas
    expect(
      doc.bands
          .expand((b) => b.elements)
          .where((e) => e.kind == ElementKind.rect),
      hasLength(1),
    );
  });

  testWidgets('of the exclusive footer pair only the one the engine prints is '
      'drawn (no note → thank-you; with a note → the note)', (tester) async {
    final doc = _footerDoc();

    await _pump(tester, doc, {
      'sales_invoice_footer_note': '',
      'cash_paid': '60.00',
      'bank_paid': '40.00',
    });
    expect(find.text(_thanks), findsOneWidget);
    expect(find.text(_note), findsNothing);

    await _pump(tester, doc, {
      'sales_invoice_footer_note': 'يسري الاسترجاع خلال ١٤ يوماً',
      'cash_paid': '60.00',
      'bank_paid': '40.00',
    });
    expect(find.text(_thanks), findsNothing);
    // a note is carried by the token; the label resolves from the values
    expect(find.text('يسري الاسترجاع خلال ١٤ يوماً'), findsOneWidget);
    expect(find.text(_note), findsNothing);
  });

  testWidgets('payment rows show the sample amounts, never the raw key', (
    tester,
  ) async {
    final doc = _footerDoc();
    final payload = buildPrintScenarios().first.payload;
    final values = withSamplePaymentSplit(
      TemplateRenderPipeline.buildValues(doc, payload),
      payload,
    );
    await _pump(tester, doc, values);

    expect(find.text('cash_paid'), findsNothing);
    expect(find.text('bank_paid'), findsNothing);
    expect(find.text(values['cash_paid']!), findsOneWidget);
    expect(find.text(values['bank_paid']!), findsOneWidget);

    // and with no data at all the key is still never drawn raw
    await _pump(tester, doc, const {'sales_invoice_footer_note': ''});
    expect(find.text('cash_paid'), findsNothing);
    expect(find.text('bank_paid'), findsNothing);
  });

  group('canvasElementText / unprintedElementIds', () {
    final doc = _footerDoc();
    final footer = doc.bands.firstWhere((b) => b.id == BandId.footer);
    TemplateElement byLabel(String label) =>
        footer.elements.firstWhere((e) => e.labelAr == label);

    test('the engine rule marks exactly one of the pair unprinted', () {
      final blank = unprintedElementIds(footer, {
        'sales_invoice_footer_note': '',
        'cash_paid': '1',
        'bank_paid': '1',
      });
      expect(blank.contains(byLabel(_note).id), isTrue);
      expect(blank.contains(byLabel(_thanks).id), isFalse);

      final noted = unprintedElementIds(footer, {
        'sales_invoice_footer_note': 'x',
        'cash_paid': '1',
        'bank_paid': '1',
      });
      expect(noted.contains(byLabel(_note).id), isFalse);
      expect(noted.contains(byLabel(_thanks).id), isTrue);
    });

    test('hideWhenZero / empty field values are not drawn either', () {
      final cash = footer.elements.firstWhere(
        (e) => e.contentKey == 'cash_paid',
      );
      final unprinted = unprintedElementIds(footer, {
        'sales_invoice_footer_note': '',
        'cash_paid': '',
      });
      expect(unprinted, contains(cash.id));
      expect(
        canvasElementText(cash, const {'cash_paid': ''}, printed: false),
        '',
      );
    });

    test('tokens resolve from the sample; page tokens read 1; unknown tokens '
        'become a dash, never a raw {name}', () {
      final el = TemplateElement(
        id: 'x',
        contentKey: '',
        xMm: 0,
        yMm: 0,
        wMm: 50,
        hMm: 5,
        labelAr:
            'صفحة {page_number} من {page_count} · {invoice_number} · {nope}',
      );
      final text = canvasElementText(el, const {'invoice_number': 'INV-1'});
      expect(text, 'صفحة 1 من 1 · INV-1 · —');
      expect(text, isNot(contains('{')));
    });

    test('a text field with neither value nor label shows a dash', () {
      final el = TemplateElement(
        id: 'y',
        contentKey: 'bank_paid',
        xMm: 0,
        yMm: 0,
        wMm: 50,
        hMm: 5,
      );
      expect(canvasElementText(el, const {'bank_paid': ''}), kCanvasUnresolved);
    });
  });

  test('sample payment split fills only empty cash/bank keys', () {
    final payload = buildPrintScenarios().first.payload;
    final filled = withSamplePaymentSplit(const {
      'cash_paid': '',
      'bank_paid': '',
      'click_paid': '',
      'customer_name': 'x',
    }, payload);
    expect(filled['cash_paid'], isNot(''));
    expect(filled['bank_paid'], isNot(''));
    expect(filled['click_paid'], '');
    expect(filled['customer_name'], 'x');
    expect(
      double.parse(filled['cash_paid']!) + double.parse(filled['bank_paid']!),
      closeTo(payload.paid, .02),
    );
    // a value the scenario really has is never overwritten
    expect(
      withSamplePaymentSplit(const {'cash_paid': '7.00'}, payload)['cash_paid'],
      '7.00',
    );
  });
}
