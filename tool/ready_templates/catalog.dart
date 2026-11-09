import 'dart:convert';

import 'layouts.dart';
import 'specs.dart';

/// Bump when a design's content changes: installed copies that the owner never
/// touched are then replaced in place; edited ones get the new revision beside.
const readyCatalogRevision = 1;

/// Document kit id → document type used by the template bindings.
const _documentTypes = {'sales': 'sales_invoice'};

/// The design shown first for each paper and installed automatically when that
/// paper has no template of its own.
const _autoInstallStyle = 'classic';

Map<String, Object?> _entry(
  PaperKit paper,
  StyleKit style,
  DocumentKit document,
  String file,
) {
  final template = salesInvoice(paper, style, document);
  return {
    'id': template['id'],
    'revision': readyCatalogRevision,
    'file': file,
    'name': template['name'],
    'type': template['type'],
    'category': template['templateCategory'],
    'documentType': _documentTypes[document.id],
    'paper': paper.label,
    'paperWidth': paper.width,
    'style': style.id,
    'styleName': style.name,
    'autoInstall': style.id == _autoInstallStyle,
  };
}

/// `assets/invoice_templates/ready/index.json`: the catalog the app reads.
/// [fileOf] maps a design to its path relative to `assets/invoice_templates/`.
String generatedCatalog(
  String Function(PaperKit, StyleKit, DocumentKit) fileOf,
) {
  final designs = [
    for (final paper in papers)
      for (final style in styles)
        for (final document in documents)
          _entry(paper, style, document, fileOf(paper, style, document)),
  ];
  const encoder = JsonEncoder.withIndent('  ');
  return '${encoder.convert({'schemaVersion': 1, 'designs': designs})}\n';
}
