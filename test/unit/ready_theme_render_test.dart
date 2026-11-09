// All 42 ready designs in three accents: recolouring never moves, resizes or
// re-flows anything (so no overflow or overlap can appear that the default
// colours did not have), only role-tagged colours change, and text on an
// accent fill stays readable, including for a light accent.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/ready_design_rows.dart';
import 'package:picpos_erp/data/database/ready_design_theme.dart';
import 'package:picpos_erp/domain/models/ready_gallery.dart';
import 'package:picpos_erp/domain/printing/print_test_scenarios.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/domain/printing/template_theme_resolver.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import '../helpers/pdf_probe.dart';
import '../helpers/ready_theme_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final entries = readyEntries();

  test('the catalog has 42 designs and 14 of them carry a theme', () {
    expect(entries, hasLength(42));
    final themable = [
      for (final e in entries)
        if (readyDesignTheme({
              'tableSettings': (_table(readyAssetText(e.file))),
            }) !=
            null)
          e.id,
    ];
    expect(themable, hasLength(14));
  });

  for (final e in entries) {
    test('${e.id}: three accents keep the layout and recolour only roles', () {
      final asset = readyAssetText(e.file);
      final base = layoutReadyDesign(asset);
      final baseOps = opsOf(base.pages);
      final baseGeometry = geometryOf(base.pages);
      final themed = base.document.theme != null;

      for (final accent in kSweepAccents) {
        final run = layoutReadyDesign(
          asset,
          choice: ReadyThemeChoice(accent: accent),
        );
        expect(geometryOf(run.pages), baseGeometry, reason: '$accent layout');
        expect(run.pages.length, base.pages.length, reason: accent);
        final ops = opsOf(run.pages);
        if (!themed) {
          expect(ops, baseOps, reason: '$accent: a plain design is untouched');
          continue;
        }
        expect(ops, isNot(baseOps), reason: '$accent did not apply');
        expect(
          ops.where((o) => o.contains('@')),
          isEmpty,
          reason: '$accent: an unresolved role reached the painter',
        );

        // Text on an accent fill is readable.
        final doc = run.document.resolveTheme();
        final theme = run.document.theme!;
        for (final b in doc.bands) {
          for (final el in b.elements) {
            final fill = el.boxStyle.fillHex;
            if (fill == null || el.colorHex == null) continue;
            if (fill != theme.accent && fill != theme.accentSoft) continue;
            if (el.kind == ElementKind.rect) continue;
            expect(
              contrastRatio(fill, el.colorHex!),
              greaterThanOrEqualTo(4.5),
              reason: '${e.id} $accent ${el.id}: $fill under ${el.colorHex}',
            );
          }
        }
        final table = doc.table;
        if (table?.headerBackgroundHex == theme.accent) {
          expect(
            contrastRatio(table!.headerBackgroundHex!, table.headerTextHex!),
            greaterThanOrEqualTo(4.5),
            reason: '${e.id} $accent table header',
          );
        }
      }
    });
  }

  for (final e in entries.where(
    (e) => e.style == 'modern' && e.id.contains('_sales_modern'),
  )) {
    test(
      '${e.id}: renders a PDF in every accent with the same page count',
      () async {
        final asset = readyAssetText(e.file);
        final scenario = buildPrintScenarios().first;
        Future<int> pages(ReadyThemeChoice? choice) async {
          final rows = readyDesignRows(applyReadyThemeChoice(asset, choice));
          final bytes = await TemplateRenderPipeline.render(
            template: rows.template,
            orderedElements: TemplatedInvoiceService.orderElementsForPrint(
              rows.elements,
            ),
            tableSettings: rows.tableSettings,
            payload: scenario.payload,
            items: scenario.items,
          );
          return probePdf(bytes).pageCount;
        }

        final base = await pages(null);
        for (final accent in kSweepAccents) {
          expect(
            await pages(ReadyThemeChoice(accent: accent)),
            base,
            reason: '${e.id} $accent',
          );
        }
      },
    );
  }
}

Map<String, dynamic> _table(String asset) =>
    ((jsonDecode(asset) as Map)['tableSettings'] as Map)
        .cast<String, dynamic>();
