// Colour-theme previews: the sales designs of the visual check rendered in
// three accents. `INVOICE_THEME_PREVIEWS=1` also writes the PDFs to
// `D:\qa\template-previews\themes\` (`dart run tool/ready_templates/preview.dart
// --themes`). Always runs: each render must be a non-empty one-page PDF.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/ready_design_rows.dart';
import 'package:picpos_erp/data/database/ready_design_theme.dart';
import 'package:picpos_erp/domain/models/ready_gallery.dart';
import 'package:picpos_erp/domain/printing/print_test_scenarios.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import '../helpers/pdf_probe.dart';
import '../helpers/ready_theme_harness.dart';

const _designs = [
  'ready_a4_sales_modern',
  'ready_a5_sales_modern',
  'ready_a5_sales_tax',
  'ready_80mm_sales_modern',
  'ready_58mm_sales_modern',
  'ready_58mm_sales_compact',
];

const _outDir = r'D:\qa\template-previews\themes';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final write = Platform.environment['INVOICE_THEME_PREVIEWS'] == '1';
  final entries = {for (final e in readyEntries()) e.id: e};

  for (final id in _designs) {
    for (final accent in [null, ...kSweepAccents]) {
      final label = accent == null ? 'default' : accent.substring(1);
      test('$id in $label renders one page', () async {
        final asset = readyAssetText(entries[id]!.file);
        final rows = readyDesignRows(
          applyReadyThemeChoice(
            asset,
            accent == null ? null : ReadyThemeChoice(accent: accent),
          ),
        );
        final scenario = buildPrintScenarios().first;
        final bytes = await TemplateRenderPipeline.render(
          template: rows.template,
          orderedElements: TemplatedInvoiceService.orderElementsForPrint(
            rows.elements,
          ),
          tableSettings: rows.tableSettings,
          payload: scenario.payload,
          items: scenario.items.take(5).toList(),
        );
        expect(bytes, isNotEmpty);
        expect(probePdf(bytes).pageCount, 1, reason: '$id $label');
        if (write) {
          Directory(_outDir).createSync(recursive: true);
          File('$_outDir\\${id}__$label.pdf').writeAsBytesSync(bytes);
        }
      });
    }
  }
}
