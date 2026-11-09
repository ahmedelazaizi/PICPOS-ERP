import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/print_values.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/paint_plan.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

void main() {
  // الغائب، الصفر، الموجب، والمجهول: لا تُسقط الشروط بياناتٍ بالخطأ.
  for (final scenario in [
    (condition: 'has_logo == 1', logo: false, discount: 0.0, visible: false),
    (condition: 'has_logo == 1', logo: true, discount: 0.0, visible: true),
    (condition: 'has_logo == 0', logo: false, discount: 0.0, visible: true),
    (condition: 'discount > 0', logo: false, discount: 0.0, visible: false),
    (condition: 'discount > 0', logo: false, discount: 5.0, visible: true),
    (condition: 'unknown_key > 0', logo: false, discount: 0.0, visible: true),
    (condition: 'broken condition', logo: false, discount: 0.0, visible: true),
    (condition: 'branch_name > 0', logo: false, discount: 0.0, visible: false),
    (condition: 'qr_code == WRONG', logo: false, discount: 0.0, visible: false),
    (condition: 'barcode == WRONG', logo: false, discount: 0.0, visible: false),
    (
      condition: 'customer_name != عميل نقدي',
      logo: false,
      discount: 0.0,
      visible: false,
    ),
  ]) {
    test(
      '${scenario.condition}, logo=${scenario.logo}, discount=${scenario.discount}',
      () {
        final document = conditionDocument(scenario.condition);
        final payload = PrintPayload(
          invoiceNumber: 'INV-1',
          date: DateTime(2026, 11, 8),
          companyName: 'متجر',
          companyAddress: '',
          companyPhone: '',
          subtotal: 100,
          discount: scenario.discount,
          tax: 0,
          deliveryFee: 0,
          total: 100,
          paid: 100,
          remaining: 0,
          hasLogo: scenario.logo,
          customerName: 'عميل نقدي',
        );
        final values = TemplateRenderPipeline.buildValues(document, payload);
        final pages = LayoutEngine.paginate(
          document: document,
          rows: [],
          values: values,
        );
        final printed = pages
            .expand((page) => planPage(page))
            .map((op) => op.text);
        expect(printed.contains('conditional block'), scenario.visible);
        expect(values.containsKey('unknown_key'), isFalse);
      },
    );
  }
}

TemplateDocument conditionDocument(String condition) => TemplateDocument(
  paper: const PaperSpec(
    widthMm: 210,
    heightMm: 297,
    margins: MarginsMm.all(10),
  ),
  bands: [
    TemplateBand(
      id: BandId.info,
      heightMm: 10,
      elements: [
        TemplateElement(
          id: 'conditional',
          contentKey: '',
          labelAr: 'conditional block',
          xMm: 0,
          yMm: 0,
          wMm: 100,
          hMm: 10,
          condition: condition,
        ),
      ],
    ),
  ],
);
