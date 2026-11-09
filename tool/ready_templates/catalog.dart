import 'dart:convert';

import 'layouts.dart';
import 'specs.dart';

/// The catalog's current revision. Bump it when a design is added or changed,
/// and give only those designs the new revision (see [PaperKit.since]): an
/// installed copy the owner never touched is replaced in place when its
/// design's revision rises; an edited one gets the new revision beside it.
/// Revision 2 added the A5 and 58 mm sets; the A4 and 80 mm designs are
/// unchanged and stay at revision 1.
const readyCatalogRevision = 2;

/// Document kit id → document type used by the template bindings.
const _documentTypes = {'sales': 'sales_invoice'};

/// The design shown first for each paper and installed automatically when that
/// paper has no template of its own.
const _autoInstallStyle = 'classic';

/// Papers whose classic design is installed automatically. A5 shares the A4
/// document context (type `a4`), so an automatic A5 could stand in for a
/// missing A4 template and change what an existing install prints; the 58 mm
/// roll could likewise take the thermal invoice default from an 80 mm
/// install that deleted its 58 mm seeds. Both are gallery-only.
const _autoInstallPapers = {'a4', '80mm'};

Map<String, Object?> _entry(
  PaperKit paper,
  StyleKit style,
  DocumentKit document,
  String file,
) {
  final template = salesInvoice(paper, style, document);
  return {
    'id': template['id'],
    'revision': paper.since,
    'file': file,
    'name': template['name'],
    'type': template['type'],
    'category': template['templateCategory'],
    'documentType': _documentTypes[document.id],
    'paper': paper.label,
    'paperWidth': paper.width,
    'style': style.id,
    'styleName': style.name,
    'autoInstall':
        style.id == _autoInstallStyle && _autoInstallPapers.contains(paper.id),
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
