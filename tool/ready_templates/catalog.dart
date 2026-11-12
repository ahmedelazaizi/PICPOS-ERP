import 'dart:convert';
import 'dart:math' as math;

import 'documents.dart';
import 'layouts.dart';
import 'specs.dart';

/// The catalog's current revision. Bump it when a design is added or changed,
/// and give only those designs the new revision (see [PaperKit.since]): an
/// installed copy the owner never touched is replaced in place when its
/// design's revision rises; an edited one gets the new revision beside it.
/// Revision 2 added the A5 and 58 mm sets; revision 3 the sales-return,
/// purchase, purchase-return and statement designs (see [DocumentKit.since]).
/// The A4 and 80 mm sales designs stayed at revision 1 until revision 5.
///
/// Revision 4 tags the modern designs' accent colours with theme
/// roles (see [StyleRoles] and [themedSince]): the roles resolve to the same
/// literals by default, so the rendered output is unchanged, but the stored
/// design differs, so those designs (and only those) move to revision 4.
///
/// Revision 6 closes the payment card on A4/A5 up on its own rows and gives
/// the statements a collapsing party card and extras frame (see
/// [collapseRowsSince]); only the designs that changed move to it.
///
/// Revision 7 makes the tax summary grow with the number of tax rates (one
/// slot per rate, see [taxSummarySince]); only the tax designs move to it.
const readyCatalogRevision = 7;

/// The catalog revision that added the theme roles to a themed style.
const themedSince = 4;

/// The catalog revision that made the empty blocks collapse (customer card of
/// a cash customer, unset company lines, empty meta rows, payment card without
/// payments, logo placeholder without a logo). Every design carries the new
/// flags, so every design moves to this revision.
const emptyBlocksSince = 5;

/// The catalog revision that made the A4/A5 payment card (and the tax summary
/// under it) an independent collapsing stack, and the statements' party card
/// and extras frame collapsible. Designs whose layout did not change (the 80 mm
/// and 58 mm rolls, a document without a payment card) stay at revision 5.
const collapseRowsSince = 6;

/// The catalog revision whose tax summary has one collapsing slot per tax rate
/// (before, a single fixed box clipped every rate after the first).
const taxSummarySince = 7;

/// Whether [document] on [paper] changed in revision [collapseRowsSince].
bool _collapseRowsChanged(
  PaperKit paper,
  StyleKit style,
  DocumentKit document,
) {
  if (paper.continuous) return false;
  return document.kind == 'statement' ||
      document.profile.payments.isNotEmpty ||
      style.id == 'tax';
}

/// The design shown first for each paper and installed automatically when that
/// paper has no template of its own.
const _autoInstallStyle = 'classic';

/// Papers whose classic design is installed automatically. A5 shares the A4
/// document context (type `a4`), so an automatic A5 could stand in for a
/// missing A4 template and change what an existing install prints; the 58 mm
/// roll could likewise take the thermal invoice default from an 80 mm
/// install that deleted its 58 mm seeds. Both are gallery-only, and so is every
/// document type other than the sales invoice: their print paths keep using the
/// built-in generators until the owner activates a design.
const _autoInstallPapers = {'a4', '80mm'};

Map<String, Object?> _entry(
  PaperKit paper,
  StyleKit style,
  DocumentKit document,
  String file,
) {
  final template = readyDesign(paper, style, document);
  return {
    'id': template['id'],
    'revision': math.max(
      math.max(
        math.max(math.max(paper.since, document.since), emptyBlocksSince),
        style.themed ? themedSince : 0,
      ),
      math.max(
        _collapseRowsChanged(paper, style, document) ? collapseRowsSince : 0,
        style.id == 'tax' ? taxSummarySince : 0,
      ),
    ),
    'file': file,
    'name': template['name'],
    'type': template['type'],
    'category': template['templateCategory'],
    'documentType': document.documentType,
    'paper': paper.label,
    'paperWidth': paper.width,
    'style': style.id,
    'styleName': style.name,
    'autoInstall':
        document.documentType == 'sales_invoice' &&
        style.id == _autoInstallStyle &&
        _autoInstallPapers.contains(paper.id),
  };
}

/// `assets/invoice_templates/ready/index.json`: the catalog the app reads.
/// [fileOf] maps a design to its path relative to `assets/invoice_templates/`.
String generatedCatalog(
  String Function(PaperKit, StyleKit, DocumentKit) fileOf,
) {
  final designs = [
    for (final (paper, style, document) in [...salesDesigns(), ...newDesigns()])
      _entry(paper, style, document, fileOf(paper, style, document)),
  ];
  const encoder = JsonEncoder.withIndent('  ');
  return '${encoder.convert({'schemaVersion': 1, 'designs': designs})}\n';
}
