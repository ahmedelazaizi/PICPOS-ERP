import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/pdf_painter.dart';

import 'pdf_style_commands.dart';

const _paper = PaperSpec(widthMm: 120, heightMm: 90, margins: MarginsMm.all(2));
void registerInvoicePdfStyleTests() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final kind in [ElementKind.rect, ElementKind.text]) {
    test(
      '$kind paints fill border stroke and rounded corners in the PDF stream',
      () async {
        final doc = TemplateDocument(
          paper: _paper,
          bands: [
            TemplateBand(
              id: BandId.info,
              heightMm: 20,
              elements: [
                TemplateElement(
                  id: 'box',
                  contentKey: '',
                  labelAr: 'text',
                  xMm: 0,
                  yMm: 0,
                  wMm: 90,
                  hMm: 20,
                  kind: kind,
                  boxStyle: const ElementBoxStyle(
                    fillHex: '#FF0000',
                    borderHex: '#0000FF',
                    borderWidth: 2,
                    radiusMm: 3,
                  ),
                ),
              ],
            ),
          ],
        );
        final commands = pdfPageDrawingCommands(
          await PdfPainter.paint(
            pages: LayoutEngine.paginate(document: doc, rows: []),
          ),
        );
        expect(commands, contains('1 0 0 rg'));
        expect(commands, contains('0 0 1 RG'));
        expect(commands, contains('2 w'));
        expect(
          RegExp(r'\sc\b').hasMatch(commands),
          isTrue,
          reason: 'Rounded corners require cubic curve operators',
        );
      },
    );
  }

  test(
    'bilingual header color fill zebra and dashed header rule reach PDF operators',
    () async {
      const doc = TemplateDocument(
        paper: _paper,
        bands: [
          TemplateBand(id: BandId.details, heightMm: 0, growsWithData: true),
        ],
        table: TableSpec(
          columns: [
            TableColumn(key: 'name', labelAr: 'الصنف', labelEn: 'Item'),
          ],
          bilingualHeaders: true,
          headerTextHex: '#FF0000',
          headerBackgroundHex: '#0000FF',
          alternateRowHex: '#00FF00',
          headerBottomRule: true,
          lineColorHex: '#FF00FF',
          lineWidth: 2,
          lineDash: 'dashed',
        ),
      );
      final commands = pdfPageDrawingCommands(
        await PdfPainter.paint(
          pages: LayoutEngine.paginate(
            document: doc,
            rows: [
              ['one'],
              ['two'],
            ],
          ),
        ),
      );
      expect(commands, contains('1 0 0 rg'));
      expect(commands, contains('0 0 1 rg'));
      expect(commands, contains('0 1 0 rg'));
      expect(commands, contains('1 0 1 RG'));
      expect(commands, contains('2 w'));
      expect(commands, contains('[3 3] 0 d'));
    },
  );
}
