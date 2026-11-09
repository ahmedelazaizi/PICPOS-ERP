import 'dart:convert';
import 'dart:io';

import 'package:picpos_erp/data/database/ready_design_rows.dart';
import 'package:picpos_erp/data/database/ready_design_theme.dart';
import 'package:picpos_erp/domain/models/ready_gallery.dart';
import 'package:picpos_erp/domain/printing/print_test_scenarios.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/paint_plan.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

/// Three accents for the render sweeps: a dark one, a deep red and a light
/// yellow (the contrast stress case).
const kSweepAccents = ['#0F766E', '#9F1239', '#F5D90A'];

typedef ReadyEntry = ({String id, String file, String style, String paper});

String readyAssetText(String file) =>
    File('assets/invoice_templates/$file').readAsStringSync();

List<ReadyEntry> readyEntries() {
  final index = jsonDecode(readyAssetText('ready/index.json')) as Map;
  return [
    for (final d in (index['designs'] as List).cast<Map<String, dynamic>>())
      (
        id: d['id'] as String,
        file: d['file'] as String,
        style: d['style'] as String,
        paper: d['paper'] as String,
      ),
  ];
}

/// A design file laid out exactly like the print path does, with the
/// gallery's [choice] applied first (`null` ⇒ the design as shipped).
({TemplateDocument document, List<PositionedPage> pages}) layoutReadyDesign(
  String asset, {
  ReadyThemeChoice? choice,
}) {
  final rows = readyDesignRows(applyReadyThemeChoice(asset, choice));
  final document = TemplateRenderPipeline.buildDocument(
    template: rows.template,
    orderedElements: TemplatedInvoiceService.orderElementsForPrint(
      rows.elements,
    ),
    tableSettings: rows.tableSettings,
  );
  final scenario = buildPrintScenarios().first;
  final pages = LayoutEngine.paginate(
    document: document,
    rows: TemplateRenderPipeline.buildRows(
      scenario.items,
      document.table,
      scenario.payload.decimals,
    ),
    values: TemplateRenderPipeline.buildValues(document, scenario.payload),
  );
  return (document: document, pages: pages);
}

/// Every geometry-and-text fact of a page, without any colour.
List<String> geometryOf(List<PositionedPage> pages) => [
  for (final p in pages) ...[
    '${p.widthMm}x${p.heightMm}',
    for (final e in p.elements)
      '${e.id}|${e.xMm}|${e.yMm}|${e.wMm}|${e.hMm}|${e.text}|${e.fontSize}',
    for (final t in p.tables) '${t.rows.length}',
  ],
];

/// Every paint op, colours included.
List<String> opsOf(List<PositionedPage> pages) => [
  for (final p in pages)
    for (final op in planPage(p))
      [
        op.kind,
        op.leftMm,
        op.topMm,
        op.widthMm,
        op.heightMm,
        op.text,
        op.colorHex,
        op.backgroundHex,
        op.boxStyle.fillHex,
        op.boxStyle.borderHex,
      ].join('|'),
];
